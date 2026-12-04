-- Fore · 10_sales_insights.sql · Điều chuyển bill và báo cáo bán hàng.
-- Chạy SAU 09_admin.sql. Các hàm ghi đều kiểm tra nhân viên và quán hiện hành.

-- Chỉ cho phép thay bàn qua RPC có ghi nhật ký.
create or replace function bills_guard() returns trigger
language plpgsql as $$
begin
  if current_setting('fore.table_move', true) = 'on'
     and new.table_id is distinct from old.table_id then
    if old.status <> 'open' or new.status <> 'open' or old.bill_type <> 'dine_in' or new.bill_type <> 'dine_in' then
      raise exception 'BILL_MOVE_INVALID';
    end if;
    return new;
  end if;
  if new.id <> old.id or new.bill_no <> old.bill_no or new.shift_id <> old.shift_id
     or new.table_id is distinct from old.table_id or new.bill_type <> old.bill_type
     or new.opened_at <> old.opened_at or new.opened_by <> old.opened_by then
    raise exception 'Không được sửa thông tin gốc của bill' using errcode = '42501';
  end if;
  if new.status <> old.status and not (
       (old.status = 'open' and new.status in ('paid','cancelled')) or
       (old.status = 'paid' and new.status = 'cancelled')) then
    raise exception 'Chuyển trạng thái bill không hợp lệ' using errcode = '42501';
  end if;
  if old.status = 'cancelled' then raise exception 'Bill đã hủy không được sửa' using errcode = '42501'; end if;
  return new;
end $$;

create or replace function bill_move_table(p_bill uuid, p_table uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := app_shop_id(); v_from uuid;
begin
  perform _require_staff();
  select table_id into v_from from bills where id=p_bill and shop_id=v_shop and status='open' and bill_type='dine_in' for update;
  if not found then raise exception 'BILL_NOT_OPEN'; end if;
  if not exists(select 1 from dining_tables where id=p_table and shop_id=v_shop and active) then raise exception 'TABLE_NOT_FOUND'; end if;
  if exists(select 1 from bills where table_id=p_table and status='open' and id<>p_bill) then raise exception 'TABLE_OCCUPIED'; end if;
  perform set_config('fore.table_move','on',true);
  update bills set table_id=p_table where id=p_bill;
  perform set_config('fore.table_move','off',true);
  perform _audit('move_table','bills',p_bill,jsonb_build_object('from',v_from,'to',p_table));
exception when unique_violation then
  perform set_config('fore.table_move','off',true); raise exception 'TABLE_OCCUPIED';
end $$;

create or replace function bill_merge(p_source uuid, p_target uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := app_shop_id(); v_src bills%rowtype; v_dst bills%rowtype; v_line record;
begin
  perform _require_staff();
  if p_source=p_target then raise exception 'BILL_MERGE_INVALID'; end if;
  select * into v_src from bills where id=p_source and shop_id=v_shop for update;
  select * into v_dst from bills where id=p_target and shop_id=v_shop for update;
  if v_src.id is null or v_dst.id is null or v_src.status<>'open' or v_dst.status<>'open'
     or v_src.shift_id<>v_dst.shift_id or v_src.bill_type<>'dine_in' or v_dst.bill_type<>'dine_in'
     or v_src.table_id=v_dst.table_id or v_src.discount>0 or v_dst.discount>0
     or v_src.customer_id is not null or v_dst.customer_id is not null
     or v_src.voucher_id is not null or v_dst.voucher_id is not null
     or v_src.points_redeemed>0 or v_dst.points_redeemed>0 then raise exception 'BILL_MERGE_INVALID'; end if;
  for v_line in select * from bill_lines where bill_id=p_source and voided_at is null order by created_at,id loop
    update bill_lines set voided_at=now(), voided_by=app_staff_id(), void_reason='Gộp bill #'||v_dst.bill_no where id=v_line.id;
    insert into bill_lines(shop_id,bill_id,size_id,qty,unit_price,created_by)
      values(v_shop,p_target,v_line.size_id,v_line.qty,v_line.unit_price,app_staff_id());
  end loop;
  update bills set status='cancelled', cancelled_by=app_staff_id(), cancelled_at=now(), cancel_reason='Gộp vào bill #'||v_dst.bill_no where id=p_source;
  perform _audit('merge_bill','bills',p_source,jsonb_build_object('target',p_target));
end $$;

-- Tách món chỉ định sang bill mang đi mới; dòng nguồn được giữ làm lịch sử và thay bằng dòng còn lại.
create or replace function bill_split_to_takeaway(p_bill uuid, p_lines jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := app_shop_id(); v_src bills%rowtype; v_new uuid; v_line record; v_qty integer; v_shift uuid;
begin
  perform _require_staff();
  select * into v_src from bills where id=p_bill and shop_id=v_shop and status='open' for update;
  if not found or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'BILL_SPLIT_INVALID'; end if;
  if v_src.discount>0 or v_src.customer_id is not null or v_src.voucher_id is not null or v_src.points_redeemed>0 then raise exception 'BILL_SPLIT_DISCOUNTED'; end if;
  v_shift := _open_shift_id();
  insert into bills(shop_id,shift_id,bill_type,opened_by) values(v_shop,v_shift,'take_away',app_staff_id()) returning id into v_new;
  for v_line in select l.* from bill_lines l join jsonb_to_recordset(p_lines) x(id uuid,qty integer) on x.id=l.id
      where l.bill_id=p_bill and l.voided_at is null loop
    select (j.value->>'qty')::integer into v_qty from jsonb_array_elements(p_lines) as j(value) where j.value->>'id'=v_line.id::text;
    if v_qty is null or v_qty<1 or v_qty>v_line.qty then raise exception 'BILL_SPLIT_QTY_INVALID'; end if;
    update bill_lines set voided_at=now(),voided_by=app_staff_id(),void_reason='Tách sang bill mới' where id=v_line.id;
    if v_qty<v_line.qty then insert into bill_lines(shop_id,bill_id,size_id,qty,unit_price,created_by)
      values(v_shop,p_bill,v_line.size_id,v_line.qty-v_qty,v_line.unit_price,app_staff_id()); end if;
    insert into bill_lines(shop_id,bill_id,size_id,qty,unit_price,created_by)
      values(v_shop,v_new,v_line.size_id,v_qty,v_line.unit_price,app_staff_id());
  end loop;
  if not exists(select 1 from bill_lines where bill_id=v_new and voided_at is null) then raise exception 'BILL_SPLIT_INVALID'; end if;
  perform _audit('split_bill','bills',p_bill,jsonb_build_object('new_bill',v_new));
  return v_new;
end $$;

-- Tổng quan sản phẩm và doanh thu theo nhân viên/ca cho quán đang chọn.
create or replace function owner_sales_insights(p_from timestamptz,p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_shop uuid:=app_shop_id(); v_items jsonb; v_staff jsonb; v_shifts jsonb; v_shops jsonb;
begin
  if not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  if p_from is null or p_to<=p_from or p_to-p_from>interval '62 days' then raise exception 'DATE_RANGE_INVALID'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('name',x.name,'qty',x.qty,'revenue',x.revenue) order by x.qty desc,x.name),'[]'::jsonb)
    into v_items from (select mi.name,sum(l.qty)::bigint qty,sum(l.qty::bigint*l.unit_price)::bigint revenue
      from bills b join bill_lines l on l.bill_id=b.id and l.voided_at is null
      join menu_sizes ms on ms.id=l.size_id join menu_items mi on mi.id=ms.item_id
      where b.shop_id=v_shop and b.status='paid' and b.paid_at>=p_from and b.paid_at<p_to group by mi.name) x;
  select coalesce(jsonb_agg(jsonb_build_object('staff_id',x.id,'name',x.full_name,'bills',x.n,'revenue',x.revenue) order by x.revenue desc),'[]'::jsonb)
    into v_staff from (select s.id,s.full_name,count(b.id)::int n,coalesce(sum(b.total_amount),0)::bigint revenue
      from staff s left join bills b on b.opened_by=s.id and b.shop_id=v_shop and b.status='paid' and b.paid_at>=p_from and b.paid_at<p_to
      where s.shop_id=v_shop and s.active group by s.id,s.full_name) x;
  select coalesce(jsonb_agg(jsonb_build_object('shift_id',x.id,'opened_at',x.opened_at,'closed_at',x.closed_at,'staff_name',x.full_name,'bills',x.n,'revenue',x.revenue) order by x.opened_at desc),'[]'::jsonb)
    into v_shifts from (select sh.id,sh.opened_at,sh.closed_at,st.full_name,count(b.id)::int n,coalesce(sum(b.total_amount),0)::bigint revenue
      from shifts sh join staff st on st.id=sh.opened_by left join bills b on b.shift_id=sh.id and b.status='paid'
      where sh.shop_id=v_shop and sh.opened_at>=p_from and sh.opened_at<p_to group by sh.id,sh.opened_at,sh.closed_at,st.full_name) x;
  select coalesce(jsonb_agg(jsonb_build_object('shop_id',x.id,'name',x.name,'bills',x.n,'revenue',x.revenue) order by x.name),'[]'::jsonb)
    into v_shops from (select s.id,s.name,count(b.id)::int n,coalesce(sum(b.total_amount),0)::bigint revenue
      from shops s join staff m on m.shop_id=s.id and m.auth_user_id=auth.uid() and m.active and m.role='owner'
      left join bills b on b.shop_id=s.id and b.status='paid' and b.paid_at>=p_from and b.paid_at<p_to
      group by s.id,s.name) x;
  return jsonb_build_object('items',v_items,'by_staff',v_staff,'by_shift',v_shifts,'by_shop',v_shops);
end $$;

revoke all on function bill_move_table(uuid,uuid),bill_merge(uuid,uuid),bill_split_to_takeaway(uuid,jsonb),owner_sales_insights(timestamptz,timestamptz) from public,anon;
grant execute on function bill_move_table(uuid,uuid),bill_merge(uuid,uuid),bill_split_to_takeaway(uuid,jsonb),owner_sales_insights(timestamptz,timestamptz) to authenticated;
