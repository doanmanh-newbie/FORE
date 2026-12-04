-- Fore · 11_loyalty.sql · Khách hàng, điểm thưởng và voucher cơ bản.
-- Chạy SAU 10_sales_insights.sql.
create table if not exists customers (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null default app_shop_id() references shops(id),
  phone text not null,
  full_name text not null default '',
  created_at timestamptz not null default now(),
  unique(shop_id,id), unique(shop_id,phone),
  check(phone ~ '^[0-9]{9,15}$')
);
alter table bills add column if not exists customer_id uuid;
alter table bills add column if not exists points_redeemed integer not null default 0 check(points_redeemed>=0);
alter table bills add column if not exists voucher_id uuid;
do $$ begin
  if not exists(select 1 from pg_constraint where conname='bills_customer_same_shop_fk') then
    alter table bills add constraint bills_customer_same_shop_fk foreign key(shop_id,customer_id) references customers(shop_id,id);
  end if;
end $$;
create table if not exists customer_point_ledger (
  id bigint generated always as identity primary key,
  shop_id uuid not null default app_shop_id() references shops(id),
  customer_id uuid not null,
  bill_id uuid,
  delta integer not null check(delta<>0),
  reason text not null,
  at timestamptz not null default now(),
  foreign key(shop_id,customer_id) references customers(shop_id,id),
  foreign key(shop_id,bill_id) references bills(shop_id,id)
);
create index if not exists customer_points_lookup on customer_point_ledger(shop_id,customer_id,at desc);
drop trigger if exists no_change_customer_points on customer_point_ledger;
create trigger no_change_customer_points before update or delete on customer_point_ledger for each row execute function prevent_mutation();

create table if not exists customer_vouchers (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null default app_shop_id() references shops(id),
  customer_id uuid not null,
  code text not null,
  discount integer not null check(discount>0),
  expires_at timestamptz,
  used_at timestamptz,
  reserved_bill_id uuid,
  created_at timestamptz not null default now(),
  foreign key(shop_id,customer_id) references customers(shop_id,id),
  foreign key(shop_id,reserved_bill_id) references bills(shop_id,id),
  unique(shop_id,code)
);

create or replace function bills_loyalty_guard() returns trigger
language plpgsql as $$
begin
  if old.status='open' and new.status='open' and
     ((old.points_redeemed>0 and new.points_redeemed=old.points_redeemed and new.discount is distinct from old.discount)
      or (old.voucher_id is not null and new.voucher_id=old.voucher_id and new.discount is distinct from old.discount)) then
    raise exception 'LOYALTY_DISCOUNT_LOCKED';
  end if;
  return new;
end $$;
drop trigger if exists bills_loyalty_guard_trg on bills;
create trigger bills_loyalty_guard_trg before update on bills for each row execute function bills_loyalty_guard();
alter table customers enable row level security;
alter table customer_point_ledger enable row level security;
alter table customer_vouchers enable row level security;
revoke all on customers,customer_point_ledger,customer_vouchers from public,anon,authenticated;

create or replace function customer_lookup(p_phone text) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_shop uuid:=app_shop_id(); v_phone text:=regexp_replace(coalesce(p_phone,''),'\D','','g'); v_customer customers%rowtype;
begin
  perform _require_staff();
  if length(v_phone)<9 or length(v_phone)>15 then raise exception 'PHONE_INVALID'; end if;
  select * into v_customer from customers where shop_id=v_shop and phone=v_phone;
  if not found then return jsonb_build_object('found',false,'phone',v_phone); end if;
  return jsonb_build_object('found',true,'id',v_customer.id,'phone',v_customer.phone,'name',v_customer.full_name,
    'points',coalesce((select sum(delta) from customer_point_ledger where customer_id=v_customer.id),0),
    'history',coalesce((select jsonb_agg(jsonb_build_object('bill_no',b.bill_no,'paid_at',b.paid_at,'total',b.total_amount) order by b.paid_at desc)
      from (select * from bills where customer_id=v_customer.id and status='paid' order by paid_at desc limit 10) b),'[]'::jsonb));
end $$;
drop trigger if exists audit_customers on customers;
create trigger audit_customers after insert or update on customers for each row execute function audit_row_change();

-- Nối hồ sơ/điểm/lịch sử vào bill detail sau khi các bảng khách hàng đã tồn tại.
create or replace function bill_detail(p_bill uuid) returns jsonb
language plpgsql stable security definer set search_path=public as $$
declare v_bill record; v_lines jsonb; v_sub bigint; v_payable bigint;
begin
  perform _require_staff();
  select b.id,b.bill_no,b.status,b.bill_type,b.table_id,b.customer_id,b.guests,b.opened_at,b.discount,b.discount_reason,
         b.total_amount,b.payment_method,b.prep_done_at,t.name table_name,a.name area_name
    into v_bill from bills b left join dining_tables t on t.id=b.table_id left join areas a on a.id=t.area_id
   where b.id=p_bill and b.shop_id=app_shop_id();
  if not found then raise exception 'NOT_FOUND'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',l.id,'size_id',l.size_id,'item_name',mi.name,'size_name',ms.size_name,
      'qty',l.qty,'unit_price',l.unit_price,'voided',l.voided_at is not null) order by l.created_at,l.id),'[]'::jsonb),
      coalesce(sum(l.qty::bigint*l.unit_price) filter(where l.voided_at is null),0)
    into v_lines,v_sub from bill_lines l join menu_sizes ms on ms.id=l.size_id join menu_items mi on mi.id=ms.item_id where l.bill_id=p_bill;
  v_payable:=case when v_bill.status='open' then greatest(v_sub-v_bill.discount,0) else coalesce(v_bill.total_amount,0) end;
  return jsonb_build_object('id',v_bill.id,'bill_no',v_bill.bill_no,'status',v_bill.status,'bill_type',v_bill.bill_type,
    'table_id',v_bill.table_id,'table_name',v_bill.table_name,'area_name',v_bill.area_name,'guests',v_bill.guests,'opened_at',v_bill.opened_at,
    'discount',v_bill.discount,'discount_reason',v_bill.discount_reason,'payment_method',v_bill.payment_method,'prep_done',v_bill.prep_done_at is not null,
    'customer',(select jsonb_build_object('id',c.id,'phone',c.phone,'name',c.full_name,
      'points',coalesce((select sum(delta) from customer_point_ledger p where p.customer_id=c.id),0),
      'history',coalesce((select jsonb_agg(jsonb_build_object('bill_no',h.bill_no,'paid_at',h.paid_at,'total',h.total_amount) order by h.paid_at desc)
        from (select bill_no,paid_at,total_amount from bills where customer_id=c.id and status='paid' order by paid_at desc limit 10) h),'[]'::jsonb))
       from customers c where c.id=v_bill.customer_id),
    'lines',v_lines,'subtotal',v_sub,'payable',v_payable);
end $$;

create or replace function bill_attach_customer(p_bill uuid,p_phone text,p_name text default '') returns jsonb
language plpgsql security definer set search_path=public as $$
declare v_shop uuid:=app_shop_id(); v_phone text:=regexp_replace(coalesce(p_phone,''),'\D','','g'); v_id uuid; v_points integer;
begin
  perform _require_staff();
  if length(v_phone)<9 or length(v_phone)>15 then raise exception 'PHONE_INVALID'; end if;
  if not exists(select 1 from bills where id=p_bill and shop_id=v_shop and status='open' for update) then raise exception 'BILL_NOT_OPEN'; end if;
  insert into customers(shop_id,phone,full_name) values(v_shop,v_phone,btrim(coalesce(p_name,'')))
    on conflict(shop_id,phone) do update set full_name=case when excluded.full_name<>'' then excluded.full_name else customers.full_name end returning id into v_id;
  update bills set customer_id=v_id where id=p_bill;
  select coalesce(sum(delta),0)::int into v_points from customer_point_ledger where customer_id=v_id;
  perform _audit('bill_customer','bills',p_bill,jsonb_build_object('customer',v_id));
  return jsonb_build_object('id',v_id,'phone',v_phone,'points',v_points);
end $$;

create or replace function bill_remove_customer(p_bill uuid) returns void
language plpgsql security definer set search_path=public as $$
begin
  perform _require_staff();
  update bills set customer_id=null,points_redeemed=0,voucher_id=null,discount=0,discount_reason=null
    where id=p_bill and shop_id=app_shop_id() and status='open';
  if not found then raise exception 'BILL_NOT_OPEN'; end if;
end $$;

create or replace function bill_redeem_points(p_bill uuid,p_points integer) returns integer
language plpgsql security definer set search_path=public as $$
declare v_bill bills%rowtype; v_points integer; v_discount integer;
begin
  perform _require_staff();
  select * into v_bill from bills where id=p_bill and shop_id=app_shop_id() and status='open' for update;
  if not found or v_bill.customer_id is null then raise exception 'CUSTOMER_REQUIRED'; end if;
  if p_points is null or p_points<0 then raise exception 'POINTS_INVALID'; end if;
  perform 1 from customers where id=v_bill.customer_id for update;
  select coalesce(sum(delta),0)::int into v_points from customer_point_ledger where customer_id=v_bill.customer_id;
  if p_points>v_points then raise exception 'POINTS_INSUFFICIENT'; end if;
  if v_bill.discount>0 then raise exception 'DISCOUNT_ALREADY_APPLIED'; end if;
  v_discount:=p_points*100;
  if v_discount>coalesce((select sum(qty*unit_price) from bill_lines where bill_id=p_bill and voided_at is null),0) then raise exception 'DISCOUNT_INVALID'; end if;
  if v_bill.voucher_id is not null then raise exception 'VOUCHER_ALREADY_APPLIED'; end if;
  update bills set points_redeemed=p_points,discount=v_discount,discount_reason=case when p_points>0 then 'Đổi điểm thành viên' else null end where id=p_bill;
  return v_discount;
end $$;

create or replace function customer_voucher_issue(p_phone text,p_code text,p_discount integer,p_expires_at timestamptz default null) returns uuid
language plpgsql security definer set search_path=public as $$
declare v_shop uuid:=app_shop_id(); v_customer uuid; v_id uuid; v_phone text:=regexp_replace(coalesce(p_phone,''),'\D','','g'); v_code text:=upper(btrim(coalesce(p_code,'')));
begin
  perform _require_owner();
  if length(v_phone)<9 or length(v_phone)>15 or v_code='' or p_discount is null or p_discount<1 then raise exception 'VOUCHER_INVALID'; end if;
  insert into customers(shop_id,phone) values(v_shop,v_phone) on conflict(shop_id,phone) do nothing;
  select id into v_customer from customers where shop_id=v_shop and phone=v_phone;
  insert into customer_vouchers(shop_id,customer_id,code,discount,expires_at) values(v_shop,v_customer,v_code,p_discount,p_expires_at) returning id into v_id;
  return v_id;
end $$;

create or replace function bill_apply_voucher(p_bill uuid,p_code text) returns integer
language plpgsql security definer set search_path=public as $$
declare v_bill bills%rowtype; v_voucher customer_vouchers%rowtype;
begin
  perform _require_staff();
  select * into v_bill from bills where id=p_bill and shop_id=app_shop_id() and status='open' for update;
  if not found then raise exception 'BILL_NOT_OPEN'; end if;
  select * into v_voucher from customer_vouchers where shop_id=app_shop_id() and upper(code)=upper(btrim(p_code)) for update;
  if not found or v_voucher.used_at is not null or (v_voucher.expires_at is not null and v_voucher.expires_at<=now())
     or (v_voucher.reserved_bill_id is not null and v_voucher.reserved_bill_id<>p_bill)
     or (v_bill.customer_id is not null and v_bill.customer_id<>v_voucher.customer_id)
     or v_bill.voucher_id is not null or v_bill.points_redeemed>0 or v_bill.discount>0 then raise exception 'VOUCHER_INVALID'; end if;
  if v_voucher.discount>coalesce((select sum(qty*unit_price) from bill_lines where bill_id=p_bill and voided_at is null),0) then raise exception 'DISCOUNT_INVALID'; end if;
  update bills set customer_id=v_voucher.customer_id,voucher_id=v_voucher.id,discount=v_voucher.discount,discount_reason='Voucher '||v_voucher.code where id=p_bill;
  update customer_vouchers set reserved_bill_id=p_bill where id=v_voucher.id;
  return v_voucher.discount;
end $$;

-- Thay thế hàm thanh toán để cộng/trừ điểm trong cùng transaction với bill và xuất kho.
create or replace function pay_bill(p_bill uuid,p_method text default 'cash',p_expected integer default null) returns integer
language plpgsql security definer set search_path=public as $$
declare v_me uuid:=_require_staff(); v_bill bills%rowtype; v_sub integer; v_total integer; v_n integer; v_earned integer;
begin
  perform _menu_apply_due();
  if p_method not in ('cash','transfer') then raise exception 'PAYMENT_METHOD_INVALID'; end if;
  select * into v_bill from bills where id=p_bill and shop_id=app_shop_id() for update;
  if not found or v_bill.status<>'open' then raise exception 'BILL_NOT_OPEN'; end if;
  select coalesce(sum(qty*unit_price),0) into v_sub from bill_lines where bill_id=p_bill and voided_at is null;
  if v_sub=0 then raise exception 'BILL_EMPTY'; end if;
  if v_bill.discount>v_sub then raise exception 'DISCOUNT_INVALID'; end if;
  v_total:=v_sub-v_bill.discount;
  if p_expected is not null and p_expected<>v_total then raise exception 'BILL_CHANGED'; end if;
  update bills set status='paid',paid_at=now(),paid_by=v_me,payment_method=p_method,total_amount=v_total where id=p_bill and status='open';
  get diagnostics v_n=row_count; if v_n=0 then raise exception 'BILL_NOT_OPEN'; end if;
  insert into stock_ledger(shift_id,ingredient_id,kind,qty_delta,ref_id,created_by)
    select v_bill.shift_id,r.ingredient_id,'sale',-sum(l.qty*r.qty)::integer,p_bill,v_me from bill_lines l join recipe_lines r on r.size_id=l.size_id
     where l.bill_id=p_bill and l.voided_at is null group by r.ingredient_id;
  if v_bill.customer_id is not null then
    if v_bill.points_redeemed>0 then insert into customer_point_ledger(shop_id,customer_id,bill_id,delta,reason)
      values(v_bill.shop_id,v_bill.customer_id,p_bill,-v_bill.points_redeemed,'Đổi điểm'); end if;
    v_earned:=greatest(floor(v_total/10000.0)::integer,0);
    if v_earned>0 then insert into customer_point_ledger(shop_id,customer_id,bill_id,delta,reason)
      values(v_bill.shop_id,v_bill.customer_id,p_bill,v_earned,'Tích điểm từ hóa đơn'); end if;
  end if;
  if v_bill.voucher_id is not null then update customer_vouchers set used_at=now(),reserved_bill_id=null where id=v_bill.voucher_id and reserved_bill_id=p_bill; end if;
  perform _audit('pay','bills',p_bill,jsonb_build_object('total',v_total,'method',p_method,'points_earned',coalesce(v_earned,0)));
  return v_total;
end $$;

create or replace function customer_cancelled_bill_trg() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if old.status='open' and new.status='cancelled' and old.voucher_id is not null then
    update customer_vouchers set reserved_bill_id=null where id=old.voucher_id and reserved_bill_id=old.id;
  end if;
  if old.status='paid' and new.status='cancelled' and old.customer_id is not null then
    insert into customer_point_ledger(shop_id,customer_id,bill_id,delta,reason)
      select shop_id,customer_id,bill_id,-delta,'Hoàn điểm do hủy hóa đơn' from customer_point_ledger
       where bill_id=old.id and reason in ('Đổi điểm','Tích điểm từ hóa đơn');
    update customer_vouchers set used_at=null where id=old.voucher_id;
  end if;
  return new;
end $$;
drop trigger if exists customer_bill_cancelled on bills;
create trigger customer_bill_cancelled after update of status on bills for each row execute function customer_cancelled_bill_trg();

revoke all on function customer_lookup(text),bill_attach_customer(uuid,text,text),bill_remove_customer(uuid),bill_redeem_points(uuid,integer),customer_voucher_issue(text,text,integer,timestamptz),bill_apply_voucher(uuid,text),pay_bill(uuid,text,integer) from public,anon;
grant execute on function customer_lookup(text),bill_attach_customer(uuid,text,text),bill_remove_customer(uuid),bill_redeem_points(uuid,integer),customer_voucher_issue(text,text,integer,timestamptz),bill_apply_voucher(uuid,text),pay_bill(uuid,text,integer) to authenticated;
