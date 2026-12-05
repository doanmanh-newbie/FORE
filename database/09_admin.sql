-- =====================================================================
-- Fore · 09_admin.sql · Quản trị nền tảng (super-admin) + chức năng kiểu Firebase
--  1) Bảng: platform_admins, error_logs, events, app_config, login_ips
--  2) is_platform_admin(): người đang đăng nhập có phải super-admin không
--  3) RPC cho app (mọi người đã đăng nhập): log_error, log_event, record_login, get_app_config
--  4) RPC cho admin web (chỉ super-admin, sai thì 'FORBIDDEN'):
--     admin_list_shops, admin_list_users, admin_list_errors, admin_event_counts,
--     admin_list_logins, admin_set_config
--  5) RLS: người dùng chỉ ghi/đọc dòng của chính mình; super-admin đọc toàn bộ
--  6) Realtime: thêm shifts, bills, bill_lines vào publication supabase_realtime (chỉ trên Supabase)
--  7) Push FCM: device_tokens + register_fcm_token / unregister_fcm_token; hàng đợi owner_notifications
--     (trigger khi nhân viên đóng ca, hủy bill đã thu, gửi yêu cầu sửa kho). Database Webhook trên
--     owner_notifications gọi Edge Function supabase/functions/send-owner-push để gửi push cho chủ quán.
--
-- Cấp quyền super-admin: KHÔNG có màn hình tự đăng ký. Chèn tay bằng SQL Editor:
--   insert into platform_admins (user_id) values ('<auth.users.id>');
--
-- Chạy SAU 08_settings.sql (cần bảng shops, staff, bills của nhiều quán).
-- File chạy lại được nhiều lần (create ... if not exists / create or replace / drop policy if exists).
-- =====================================================================

-- ---------- 1) Bảng ----------

-- Danh sách super-admin của nền tảng (không thuộc quán nào)
create table if not exists platform_admins (
  user_id     uuid primary key,                    -- auth.users.id
  created_at  timestamptz not null default now()
);

-- Lỗi app gửi lên (FlutterError.onError, PlatformDispatcher.onError)
create table if not exists error_logs (
  id           bigint generated always as identity primary key,
  created_at   timestamptz not null default now(),
  user_id      uuid default auth.uid(),            -- auth.users.id
  shop_id      uuid references shops(id),          -- quán đang chọn lúc lỗi (có thể null)
  app_version  text,
  platform     text,                               -- android / ios / web ...
  message      text not null,
  stack        text,
  context      jsonb
);
create index if not exists error_logs_created_idx on error_logs (created_at desc, id desc);
create index if not exists error_logs_user_idx    on error_logs (user_id, created_at desc);

-- Sự kiện sử dụng (mở ca, đóng ca, thanh toán...)
create table if not exists events (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  user_id     uuid default auth.uid(),
  shop_id     uuid references shops(id),
  name        text not null,
  props       jsonb
);
create index if not exists events_created_idx   on events (created_at);
create index if not exists events_name_time_idx on events (name, created_at);
create index if not exists events_user_idx      on events (user_id, created_at desc);

-- Cấu hình từ xa (bảo trì, phiên bản tối thiểu...). Khác app_settings (con số của từng quán).
create table if not exists app_config (
  key         text primary key check (key ~ '^[a-z0-9_.]{1,64}$'),
  value       jsonb not null,
  updated_at  timestamptz not null default now(),
  updated_by  uuid                                 -- auth.users.id của super-admin sửa gần nhất
);

-- Lịch sử IP đăng nhập (ghi qua record_login, IP lấy từ header của PostgREST, app không tự khai)
create table if not exists login_ips (
  id          bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid(),
  ip          text,                                -- text: header có thể không phải IP hợp lệ, không làm hỏng lần ghi
  user_agent  text,
  created_at  timestamptz not null default now()
);
create index if not exists login_ips_user_idx    on login_ips (user_id, created_at desc);
create index if not exists login_ips_created_idx on login_ips (created_at desc);

-- ---------- 2) Kiểm tra super-admin ----------
create or replace function is_platform_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from platform_admins where user_id = auth.uid())
$$;

-- Người đăng nhập có đang là thành viên (active) của quán p_shop không. Dùng trong policy nên
-- phải SECURITY DEFINER và cấp cho authenticated (giống app_shop_id). Không dùng _my_shop_ids():
-- 01_foundation thu lại quyền chạy mọi hàm sau khi cấp nên authenticated gọi nó bị permission denied.
create or replace function _is_my_shop(p_shop uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from staff
                  where auth_user_id = auth.uid() and active and shop_id = p_shop)
$$;

-- Hàm nội bộ: shop_id gửi lên chỉ được giữ nếu người gọi đúng là thành viên quán đó;
-- không có thì lấy quán đang chọn. Không raise lỗi để hàm ghi log không bao giờ làm app lỗi thêm.
create or replace function _log_shop_id(p_shop_id uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select case
           when p_shop_id is null then app_shop_id()
           when _is_my_shop(p_shop_id) then p_shop_id
           else null
         end
$$;

-- ---------- 3) RPC cho app ----------

-- Ghi một lỗi của app. Trả về id dòng vừa ghi.
create or replace function log_error(
  p_message     text,
  p_stack       text  default null,
  p_shop_id     uuid  default null,
  p_app_version text  default null,
  p_platform    text  default null,
  p_context     jsonb default null
) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_id bigint;
begin
  if v_uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  insert into error_logs (user_id, shop_id, app_version, platform, message, stack, context)
  values (v_uid,
          _log_shop_id(p_shop_id),
          left(nullif(btrim(p_app_version), ''), 50),
          left(nullif(btrim(p_platform), ''), 30),
          left(coalesce(nullif(btrim(p_message), ''), '(không có nội dung)'), 2000),
          left(p_stack, 20000),
          p_context)
  returning id into v_id;
  return v_id;
end $$;

-- Ghi một sự kiện sử dụng. Trả về id dòng vừa ghi.
create or replace function log_event(
  p_name    text,
  p_props   jsonb default null,
  p_shop_id uuid  default null
) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_name text := btrim(p_name); v_id bigint;
begin
  if v_uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if v_name is null or v_name !~ '^[a-z0-9_.]{1,64}$' then raise exception 'INPUT_INVALID'; end if;
  insert into events (user_id, shop_id, name, props)
  values (v_uid, _log_shop_id(p_shop_id), v_name, p_props)
  returning id into v_id;
  return v_id;
end $$;

-- Danh sách email được dùng trợ lý Hỏi Fore (VIP). Thêm người bằng SQL hoặc qua màn duyệt VIP của platform_admin.
-- Không có policy và không cấp quyền: app không đọc/ghi được, chỉ hàm security definer bên dưới đọc.
create table if not exists assistant_vip (
  email      text primary key check (email = lower(btrim(email))),
  note       text,
  created_at timestamptz not null default now()
);
alter table assistant_vip enable row level security;
revoke all on assistant_vip from public, anon, authenticated;

-- Yêu cầu mở VIP do chủ quán gửi từ màn Hỏi Fore để admin duyệt nhanh.
create table if not exists assistant_vip_requests (
  email          text primary key check (email = lower(btrim(email))),
  user_id        uuid not null,
  shop_id        uuid references shops(id) on delete set null,
  shop_name      text,
  requester_name text,
  note           text,
  status         text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  reviewed_by    uuid,
  reviewed_at    timestamptz
);
alter table assistant_vip_requests enable row level security;
revoke all on assistant_vip_requests from public, anon, authenticated;

-- Email trong JWT có trong danh sách VIP không (so sánh viết thường, bỏ khoảng trắng). Tài khoản không có email → false.
create or replace function assistant_email_is_vip() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from assistant_vip v
     where v.email = lower(btrim(coalesce(auth.jwt() ->> 'email', '')))
  )
$$;
revoke all on function assistant_email_is_vip() from public, anon, authenticated;

-- App hỏi trước khi mở ô nhập: chỉ chủ quán có email VIP mới allowed=true.
-- Kèm trạng thái yêu cầu của chính họ và cờ is_admin (+ pending_count) để admin duyệt ngay trong app.
create or replace function assistant_access() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_email   text := lower(btrim(coalesce(auth.jwt() ->> 'email', '')));
  v_allowed boolean := assistant_email_is_vip();
  v_admin   boolean := is_platform_admin();
  v_req     text;
  v_pending integer := 0;
begin
  if app_shop_id() is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  if v_email <> '' then
    select r.status into v_req from assistant_vip_requests r where r.email = v_email;
  end if;
  if v_admin then
    select count(*)::integer into v_pending from assistant_vip_requests r where r.status = 'pending';
  end if;
  return jsonb_build_object(
    'allowed', v_allowed,
    'is_admin', v_admin,
    'request_status', case when v_allowed then 'approved' else coalesce(v_req, 'none') end,
    'has_email', v_email <> '',
    'pending_count', v_pending
  );
end $$;
revoke all on function assistant_access() from public, anon;
grant execute on function assistant_access() to authenticated;

-- Chủ quán gửi yêu cầu mở VIP từ thẻ khóa để admin duyệt trong app.
create or replace function assistant_request_vip(p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_shop  uuid := app_shop_id();
  v_uid   uuid := auth.uid();
  v_email text := lower(btrim(coalesce(auth.jwt() ->> 'email', '')));
  v_sname text;
  v_uname text;
  v_note  text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
begin
  if v_shop is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  if v_email = '' then raise exception 'EMAIL_REQUIRED'; end if;
  if assistant_email_is_vip() then
    return jsonb_build_object('status', 'approved');
  end if;
  select sh.name into v_sname from shops sh where sh.id = v_shop;
  select st.full_name into v_uname
    from staff st
   where st.shop_id = v_shop and st.auth_user_id = v_uid and st.active
   limit 1;
  insert into assistant_vip_requests (email, user_id, shop_id, shop_name, requester_name, note, status)
  values (v_email, v_uid, v_shop, v_sname, v_uname, v_note, 'pending')
  on conflict (email) do update set
    user_id        = excluded.user_id,
    shop_id        = excluded.shop_id,
    shop_name      = excluded.shop_name,
    requester_name = excluded.requester_name,
    note           = coalesce(excluded.note, assistant_vip_requests.note),
    status         = 'pending',
    updated_at     = now(),
    reviewed_by    = null,
    reviewed_at    = null;
  return jsonb_build_object('status', 'pending');
end $$;
revoke all on function assistant_request_vip(text) from public, anon;
grant execute on function assistant_request_vip(text) to authenticated;

-- Platform admin xem danh sách yêu cầu VIP và các email đang có VIP.
create or replace function assistant_vip_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  return jsonb_build_object(
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object(
        'email', r.email,
        'shop_name', r.shop_name,
        'requester_name', r.requester_name,
        'note', r.note,
        'status', r.status,
        'updated_at', r.updated_at
      ) order by (r.status = 'pending') desc, r.updated_at desc)
      from assistant_vip_requests r
    ), '[]'::jsonb),
    'vips', coalesce((
      select jsonb_agg(jsonb_build_object(
        'email', v.email,
        'note', v.note,
        'created_at', v.created_at
      ) order by v.created_at desc, v.email)
      from assistant_vip v
    ), '[]'::jsonb),
    'daily_limit', coalesce((
      select case when jsonb_typeof(c.value) = 'number' then (c.value #>> '{}')::integer end
        from app_config c where c.key = 'assistant_daily_limit'
    ), 50)
  );
end $$;
revoke all on function assistant_vip_list() from public, anon;
grant execute on function assistant_vip_list() to authenticated;

-- Platform admin duyệt, từ chối hoặc thêm/gỡ trực tiếp một email VIP.
create or replace function assistant_vip_decide(
  p_email   text,
  p_approve boolean,
  p_note    text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_note  text := nullif(left(btrim(coalesce(p_note, '')), 200), '');
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  if v_email = '' or position('@' in v_email) = 0 then raise exception 'INPUT_INVALID'; end if;
  if coalesce(p_approve, false) then
    insert into assistant_vip (email, note)
    values (v_email, coalesce(v_note, 'đã duyệt'))
    on conflict (email) do update set
      note = coalesce(v_note, assistant_vip.note);
    update assistant_vip_requests
       set status = 'approved',
           reviewed_by = auth.uid(),
           reviewed_at = now(),
           updated_at = now()
     where email = v_email;
  else
    delete from assistant_vip where email = v_email;
    update assistant_vip_requests
       set status = 'rejected',
           reviewed_by = auth.uid(),
           reviewed_at = now(),
           updated_at = now()
     where email = v_email;
  end if;
  return jsonb_build_object('email', v_email, 'approved', coalesce(p_approve, false));
end $$;
revoke all on function assistant_vip_decide(text, boolean, text) from public, anon;
grant execute on function assistant_vip_decide(text, boolean, text) to authenticated;

-- Platform admin duyệt một lần mọi yêu cầu đang chờ (vd. cả lớp xin cùng lúc). Trả số email vừa mở VIP.
create or replace function assistant_vip_approve_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_count integer;
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  insert into assistant_vip (email, note)
  select r.email, 'đã duyệt'
    from assistant_vip_requests r
   where r.status = 'pending'
  on conflict (email) do nothing;
  update assistant_vip_requests
     set status = 'approved',
         reviewed_by = auth.uid(),
         reviewed_at = now(),
         updated_at = now()
   where status = 'pending';
  get diagnostics v_count = row_count;
  return jsonb_build_object('approved', v_count);
end $$;
revoke all on function assistant_vip_approve_all() from public, anon;
grant execute on function assistant_vip_approve_all() to authenticated;

-- Lấy một lượt hỏi trợ lý Hỏi Fore (chỉ chủ quán có email VIP). Giới hạn/quán/ngày kinh doanh (06:00 giờ VN)
-- lấy từ app_config 'assistant_daily_limit' (mặc định 50). Platform admin không bị chặn giới hạn để demo liên tục.
create or replace function assistant_take_quota() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_shop  uuid := app_shop_id();
  v_admin boolean := is_platform_admin();
  v_limit integer;
  v_used  integer;
  v_start timestamptz;
begin
  if v_shop is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  if not assistant_email_is_vip() then raise exception 'VIP_REQUIRED'; end if;
  -- khóa theo quán để hai câu hỏi cùng lúc không vượt giới hạn
  perform pg_advisory_xact_lock(hashtext('assistant_quota:' || v_shop::text));
  select case when jsonb_typeof(c.value) = 'number' then (c.value #>> '{}')::integer end
    into v_limit from app_config c where c.key = 'assistant_daily_limit';
  v_limit := coalesce(v_limit, 50);
  v_start := (date_trunc('day', (now() at time zone 'Asia/Ho_Chi_Minh') - interval '6 hours')
              + interval '6 hours') at time zone 'Asia/Ho_Chi_Minh';
  select count(*)::integer into v_used
    from events e
   where e.shop_id = v_shop and e.name = 'assistant_question' and e.created_at >= v_start;
  if not v_admin and v_used >= v_limit then
    return jsonb_build_object('allowed', false, 'used', v_used, 'limit', v_limit);
  end if;
  insert into events (user_id, shop_id, name) values (auth.uid(), v_shop, 'assistant_question');
  return jsonb_build_object('allowed', true, 'used', v_used + 1, 'limit', v_limit, 'unlimited', v_admin);
end $$;

-- Lịch sử đoạn chat Hỏi Fore đồng bộ theo tài khoản chủ + quán (chỉ đọc/ghi qua RPC).
create table if not exists assistant_conversations (
  id         text not null,
  user_id    uuid not null default auth.uid(),
  shop_id    uuid not null references shops(id) on delete cascade,
  title      text not null,
  turns      jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, shop_id, id)
);
create index if not exists assistant_conv_user_shop_idx
  on assistant_conversations (user_id, shop_id, updated_at desc);
alter table assistant_conversations enable row level security;
revoke all on assistant_conversations from public, anon, authenticated;

create or replace function assistant_conversations_list(p_limit integer default 30) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_shop  uuid := app_shop_id();
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 50);
begin
  if v_shop is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', c.id,
      'title', c.title,
      'updatedAt', c.updated_at,
      'turns', c.turns
    ) order by c.updated_at desc)
    from (
      select ac.id, ac.title, ac.updated_at, ac.turns
        from assistant_conversations ac
       where ac.user_id = auth.uid() and ac.shop_id = v_shop
       order by ac.updated_at desc
       limit v_limit
    ) c
  ), '[]'::jsonb);
end $$;

create or replace function assistant_conversation_save(
  p_id         text,
  p_title      text,
  p_turns      jsonb,
  p_updated_at timestamptz default now()
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_shop  uuid := app_shop_id();
  v_id    text := left(btrim(coalesce(p_id, '')), 120);
  v_title text := left(btrim(coalesce(p_title, '')), 120);
begin
  if v_shop is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  if v_id = '' or p_turns is null or jsonb_typeof(p_turns) <> 'array' then
    raise exception 'INPUT_INVALID';
  end if;
  insert into assistant_conversations (id, user_id, shop_id, title, turns, updated_at)
  values (v_id, auth.uid(), v_shop, coalesce(nullif(v_title, ''), 'Cuộc trò chuyện'), p_turns, coalesce(p_updated_at, now()))
  on conflict (user_id, shop_id, id) do update set
    title      = excluded.title,
    turns      = excluded.turns,
    updated_at = excluded.updated_at;
end $$;

create or replace function assistant_conversation_delete(p_id text) returns void
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := app_shop_id();
begin
  if v_shop is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  delete from assistant_conversations
   where user_id = auth.uid() and shop_id = v_shop and id = coalesce(p_id, '');
end $$;

create or replace function assistant_conversations_clear() returns void
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := app_shop_id();
begin
  if v_shop is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  delete from assistant_conversations
   where user_id = auth.uid() and shop_id = v_shop;
end $$;

revoke all on function
  assistant_conversations_list(integer),
  assistant_conversation_save(text, text, jsonb, timestamptz),
  assistant_conversation_delete(text),
  assistant_conversations_clear()
from public, anon;
grant execute on function
  assistant_conversations_list(integer),
  assistant_conversation_save(text, text, jsonb, timestamptz),
  assistant_conversation_delete(text),
  assistant_conversations_clear()
to authenticated;

-- So sánh 2 khoảng ngày kinh doanh (doanh thu, lợi nhuận, số bill, hao hụt + chênh lệch và % tăng/giảm) để AI không tự tính.
create or replace function assistant_period_compare(
  p_from_a timestamptz,
  p_to_a   timestamptz,
  p_from_b timestamptz,
  p_to_b   timestamptz
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_a      jsonb;
  v_b      jsonb;
  v_wa     jsonb;
  v_wb     jsonb;
  v_rev_a  bigint;
  v_rev_b  bigint;
  v_prof_a bigint;
  v_prof_b bigint;
  v_bill_a integer;
  v_bill_b integer;
  v_w_a    bigint;
  v_w_b    bigint;
  v_da     date;
  v_ea     date;
  v_db     date;
  v_eb     date;
begin
  if app_shop_id() is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  if p_from_a is null or p_to_a is null or p_to_a <= p_from_a or p_to_a - p_from_a > interval '62 days'
     or p_from_b is null or p_to_b is null or p_to_b <= p_from_b or p_to_b - p_from_b > interval '62 days' then
    raise exception 'DATE_RANGE_INVALID';
  end if;

  v_a := owner_profit_summary(p_from_a, p_to_a);
  v_b := owner_profit_summary(p_from_b, p_to_b);

  v_da := ((p_from_a at time zone 'Asia/Ho_Chi_Minh') - interval '6 hours')::date;
  v_ea := (((p_to_a - interval '1 second') at time zone 'Asia/Ho_Chi_Minh') - interval '6 hours')::date;
  v_db := ((p_from_b at time zone 'Asia/Ho_Chi_Minh') - interval '6 hours')::date;
  v_eb := (((p_to_b - interval '1 second') at time zone 'Asia/Ho_Chi_Minh') - interval '6 hours')::date;

  v_wa := inv_waste_overview(v_da, greatest(v_da, v_ea));
  v_wb := inv_waste_overview(v_db, greatest(v_db, v_eb));

  v_rev_a  := coalesce((v_a ->> 'revenue')::bigint, 0);
  v_rev_b  := coalesce((v_b ->> 'revenue')::bigint, 0);
  v_prof_a := case when v_a ->> 'status' = 'ok' then (v_a ->> 'profit')::bigint end;
  v_prof_b := case when v_b ->> 'status' = 'ok' then (v_b ->> 'profit')::bigint end;
  v_bill_a := coalesce((v_a ->> 'bill_count')::integer, 0);
  v_bill_b := coalesce((v_b ->> 'bill_count')::integer, 0);
  v_w_a    := coalesce((v_wa ->> 'total_value')::bigint, 0);
  v_w_b    := coalesce((v_wb ->> 'total_value')::bigint, 0);

  return jsonb_build_object(
    'ky_nay', jsonb_build_object(
      'tu', v_da, 'den', v_ea,
      'revenue', v_rev_a,
      'profit', v_prof_a,
      'profit_status', v_a ->> 'status',
      'bill_count', v_bill_a,
      'waste_value', v_w_a
    ),
    'ky_truoc', jsonb_build_object(
      'tu', v_db, 'den', v_eb,
      'revenue', v_rev_b,
      'profit', v_prof_b,
      'profit_status', v_b ->> 'status',
      'bill_count', v_bill_b,
      'waste_value', v_w_b
    ),
    'chenh_lech', jsonb_build_object(
      'revenue_diff', v_rev_a - v_rev_b,
      'revenue_pct', case when v_rev_b > 0 then round(((v_rev_a - v_rev_b)::numeric * 100.0) / v_rev_b::numeric, 1) end,
      'profit_diff', case when v_prof_a is not null and v_prof_b is not null then v_prof_a - v_prof_b end,
      'profit_pct', case when v_prof_a is not null and v_prof_b is not null and v_prof_b > 0
                         then round(((v_prof_a - v_prof_b)::numeric * 100.0) / v_prof_b::numeric, 1) end,
      'bill_diff', v_bill_a - v_bill_b,
      'waste_diff', v_w_a - v_w_b,
      'waste_pct', case when v_w_b > 0 then round(((v_w_a - v_w_b)::numeric * 100.0) / v_w_b::numeric, 1) end
    )
  );
end $$;
revoke all on function assistant_period_compare(timestamptz, timestamptz, timestamptz, timestamptz) from public, anon;
grant execute on function assistant_period_compare(timestamptz, timestamptz, timestamptz, timestamptz) to authenticated;

-- Ghi IP + user agent sau khi đăng nhập. IP lấy từ header x-forwarded-for do PostgREST chuyển vào
-- (phần tử đầu tiên là IP của máy khách); app không truyền IP nên không tự khai sai được.
create or replace function record_login() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid     uuid := auth.uid();
  v_headers json;
  v_ip      text;
begin
  if v_uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  v_headers := nullif(current_setting('request.headers', true), '')::json;
  v_ip := nullif(btrim(split_part(v_headers ->> 'x-forwarded-for', ',', 1)), '');
  insert into login_ips (user_id, ip, user_agent)
  values (v_uid, left(v_ip, 64), left(nullif(btrim(v_headers ->> 'user-agent'), ''), 500));
end $$;

-- Toàn bộ cấu hình từ xa dạng một object: {"maintenance_mode": false, "maintenance_message": "...", "min_version": "1.2.0", "force_update": true}
create or replace function get_app_config() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_LOGGED_IN'; end if;
  return coalesce((select jsonb_object_agg(c.key, c.value) from app_config c), '{}'::jsonb);
end $$;

-- ---------- 4) RPC cho admin web (đầu hàm luôn kiểm tra super-admin) ----------

-- Danh sách quán
create or replace function admin_list_shops()
returns table (
  id            uuid,
  name          text,
  code          text,
  created_at    timestamptz,
  owner_user_id uuid,
  owner_name    text,
  owner_email   text,
  member_count  bigint,
  last_bill_at  timestamptz
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  return query
  select s.id, s.name, s.code, s.created_at,
         o.auth_user_id, o.full_name, u.email::text,
         (select count(*) from staff m where m.shop_id = s.id and m.active),
         (select max(b.opened_at) from bills b where b.shop_id = s.id)
    from shops s
    left join lateral (
      select st.auth_user_id, st.full_name from staff st
       where st.shop_id = s.id and st.role = 'owner' and st.active
       order by st.created_at, st.id limit 1
    ) o on true
    left join auth.users u on u.id = o.auth_user_id
   order by s.created_at desc, s.id;
end $$;

-- Danh sách người dùng (tìm theo email / số điện thoại / tên), phân trang bằng limit/offset.
-- total_count = tổng số dòng khớp tìm kiếm (giống nhau trên mọi dòng) để admin web tính số trang.
create or replace function admin_list_users(
  p_search text    default null,
  p_limit  integer default 50,
  p_offset integer default 0
)
returns table (
  user_id           uuid,
  email             text,
  phone             text,
  full_name         text,
  shop_count        bigint,
  shop_names        text,
  last_login_at     timestamptz,
  is_platform_admin boolean,
  total_count       bigint
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_q      text    := lower(nullif(btrim(p_search), ''));
  v_limit  integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  return query
  with base as (
    select u.id, u.email::text as email, u.phone::text as phone,
           nullif(btrim(u.raw_user_meta_data ->> 'full_name'), '') as full_name
      from auth.users u
  ), filtered as (
    select b.* from base b
     where v_q is null
        or position(v_q in lower(coalesce(b.email, ''))) > 0
        or position(v_q in lower(coalesce(b.phone, ''))) > 0
        or position(v_q in lower(coalesce(b.full_name, ''))) > 0
  )
  select f.id, f.email, f.phone, f.full_name,
         (select count(*) from staff m where m.auth_user_id = f.id and m.active),
         (select string_agg(sh.name, ', ' order by sh.name)
            from staff m join shops sh on sh.id = m.shop_id
           where m.auth_user_id = f.id and m.active),
         (select max(l.created_at) from login_ips l where l.user_id = f.id),
         exists (select 1 from platform_admins pa where pa.user_id = f.id),
         count(*) over ()
    from filtered f
   order by f.email nulls last, f.id
   limit v_limit offset v_offset;
end $$;

-- Nhật ký lỗi mới nhất trước. Trang sau: truyền p_before = created_at của dòng cuối trang trước.
create or replace function admin_list_errors(
  p_limit  integer     default 50,
  p_before timestamptz default null
)
returns table (
  id          bigint,
  created_at  timestamptz,
  user_id     uuid,
  user_email  text,
  shop_id     uuid,
  shop_name   text,
  app_version text,
  platform    text,
  message     text,
  stack       text,
  context     jsonb
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  return query
  select e.id, e.created_at, e.user_id, u.email::text, e.shop_id, s.name,
         e.app_version, e.platform, e.message, e.stack, e.context
    from error_logs e
    left join auth.users u on u.id = e.user_id
    left join shops s on s.id = e.shop_id
   where p_before is null or e.created_at < p_before
   order by e.created_at desc, e.id desc
   limit v_limit;
end $$;

-- Thống kê sự kiện theo NGÀY (giờ Việt Nam) và tên sự kiện, trong [p_from, p_to).
create or replace function admin_event_counts(
  p_from timestamptz,
  p_to   timestamptz
)
returns table (
  day         date,
  name        text,
  event_count bigint,
  user_count  bigint
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  if p_from is null or p_to is null or p_from >= p_to or p_to - p_from > interval '366 days' then
    raise exception 'DATE_RANGE_INVALID';
  end if;
  return query
  select (e.created_at at time zone 'Asia/Ho_Chi_Minh')::date as d, e.name,
         count(*), count(distinct e.user_id)
    from events e
   where e.created_at >= p_from and e.created_at < p_to
   group by d, e.name
   order by d, e.name;
end $$;

-- IP đăng nhập, mới nhất trước. p_user_id = null: của mọi người dùng.
create or replace function admin_list_logins(
  p_user_id uuid    default null,
  p_limit   integer default 100
)
returns table (
  id         bigint,
  user_id    uuid,
  user_email text,
  ip         text,
  user_agent text,
  created_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare v_limit integer := least(greatest(coalesce(p_limit, 100), 1), 500);
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  return query
  select l.id, l.user_id, u.email::text, l.ip, l.user_agent, l.created_at
    from login_ips l
    left join auth.users u on u.id = l.user_id
   where p_user_id is null or l.user_id = p_user_id
   order by l.created_at desc, l.id desc
   limit v_limit;
end $$;

-- Thêm hoặc sửa một khóa cấu hình từ xa. Trả về dòng sau khi lưu.
create or replace function admin_set_config(
  p_key   text,
  p_value jsonb
) returns app_config
language plpgsql security definer set search_path = public as $$
declare v_key text := lower(btrim(p_key)); v_row app_config;
begin
  if not is_platform_admin() then raise exception 'FORBIDDEN'; end if;
  if v_key is null or v_key !~ '^[a-z0-9_.]{1,64}$' or p_value is null then
    raise exception 'INPUT_INVALID';
  end if;
  insert into app_config as c (key, value, updated_at, updated_by)
  values (v_key, p_value, now(), auth.uid())
  on conflict (key) do update
    set value = excluded.value, updated_at = excluded.updated_at, updated_by = excluded.updated_by
  returning c.* into v_row;
  return v_row;
end $$;

-- ---------- 5) Phân quyền (RLS) ----------
alter table platform_admins enable row level security;
alter table error_logs      enable row level security;
alter table events          enable row level security;
alter table app_config      enable row level security;
alter table login_ips       enable row level security;

-- Thu hết quyền rồi cấp lại tối thiểu. Không ai có quyền UPDATE/DELETE trực tiếp:
-- dọn log cũ chỉ làm bằng SQL Editor (quyền quản trị).
revoke all on platform_admins, error_logs, events, app_config, login_ips from public, anon, authenticated;

-- platform_admins: mỗi người chỉ thấy dòng của mình; super-admin thấy cả danh sách. Không ghi trực tiếp.
grant select on platform_admins to authenticated;
drop policy if exists platform_admins_read on platform_admins;
create policy platform_admins_read on platform_admins for select to authenticated
  using (user_id = (select auth.uid()) or (select is_platform_admin()));

-- error_logs, events: ghi được dòng của CHÍNH MÌNH (app thường đi qua log_error/log_event);
-- đọc dòng của mình; super-admin đọc toàn bộ.
grant select, insert (user_id, shop_id, app_version, platform, message, stack, context) on error_logs to authenticated;
drop policy if exists error_logs_insert_own on error_logs;
drop policy if exists error_logs_read       on error_logs;
create policy error_logs_insert_own on error_logs for insert to authenticated
  with check (user_id = (select auth.uid())
              and (shop_id is null or _is_my_shop(shop_id)));
create policy error_logs_read on error_logs for select to authenticated
  using (user_id = (select auth.uid()) or (select is_platform_admin()));

grant select, insert (user_id, shop_id, name, props) on events to authenticated;
drop policy if exists events_insert_own on events;
drop policy if exists events_read       on events;
create policy events_insert_own on events for insert to authenticated
  with check (user_id = (select auth.uid())
              and (shop_id is null or _is_my_shop(shop_id)));
create policy events_read on events for select to authenticated
  using (user_id = (select auth.uid()) or (select is_platform_admin()));

-- login_ips: chỉ ghi qua record_login() (IP phải lấy từ header, không cho app tự khai);
-- đọc dòng của mình; super-admin đọc toàn bộ.
grant select on login_ips to authenticated;
drop policy if exists login_ips_read on login_ips;
create policy login_ips_read on login_ips for select to authenticated
  using (user_id = (select auth.uid()) or (select is_platform_admin()));

-- app_config: app đọc qua get_app_config(); chỉ super-admin đọc trực tiếp; ghi qua admin_set_config().
grant select on app_config to authenticated;
drop policy if exists app_config_admin_read on app_config;
create policy app_config_admin_read on app_config for select to authenticated
  using ((select is_platform_admin()));

-- ---------- Quyền chạy hàm ----------
revoke all on function _log_shop_id(uuid) from public, anon, authenticated;
revoke all on function _is_my_shop(uuid) from public, anon;
grant execute on function _is_my_shop(uuid) to authenticated;   -- policy cần dùng

revoke all on function
  is_platform_admin(),
  log_error(text, text, uuid, text, text, jsonb),
  log_event(text, jsonb, uuid),
  record_login(),
  get_app_config(),
  admin_list_shops(),
  admin_list_users(text, integer, integer),
  admin_list_errors(integer, timestamptz),
  admin_event_counts(timestamptz, timestamptz),
  admin_list_logins(uuid, integer),
  admin_set_config(text, jsonb)
from public, anon;

grant execute on function
  is_platform_admin(),
  log_error(text, text, uuid, text, text, jsonb),
  log_event(text, jsonb, uuid),
  record_login(),
  get_app_config(),
  admin_list_shops(),
  admin_list_users(text, integer, integer),
  admin_list_errors(integer, timestamptz),
  admin_event_counts(timestamptz, timestamptz),
  admin_list_logins(uuid, integer),
  admin_set_config(text, jsonb)
to authenticated;

revoke all on function assistant_take_quota() from public, anon;
grant execute on function assistant_take_quota() to authenticated;

-- ---------- 6) Supabase Realtime cho ca và bill ----------
-- App nghe thay đổi của ca đang chạy và bill trong ca (lọc theo shop_id) thay cho tải lại theo giờ.
-- Realtime vẫn áp RLS: mỗi người chỉ nhận dòng của quán mình (shifts_read, bills_read, bill_lines_read).
-- Postgres thường (chạy test) không có publication supabase_realtime: bỏ qua. Chạy lại nhiều lần không lỗi.
do $realtime$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    raise notice 'Không có publication supabase_realtime (không phải Supabase): bỏ qua realtime';
    return;
  end if;
  foreach t in array array['shifts', 'bills', 'bill_lines'] loop
    if not exists (select 1 from pg_publication_tables
                    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end
$realtime$;

-- ---------- 7) Push FCM cho chủ quán ----------

-- Token FCM của từng thiết bị. Một thiết bị = một token; máy dùng chung đổi người đăng nhập thì token
-- chuyển sang người mới (register_fcm_token ghi đè user_id), nên push không tới nhầm người cũ.
create table if not exists device_tokens (
  token       text primary key check (char_length(token) between 20 and 4096),
  user_id     uuid not null,                               -- auth.users.id
  platform    text not null check (platform in ('android', 'ios', 'web', 'other')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists device_tokens_user_idx on device_tokens (user_id);

-- Hàng đợi thông báo cho chủ quán. Webhook INSERT gọi Edge Function; function ghi sent_at / error.
create table if not exists owner_notifications (
  id          bigint generated always as identity primary key,
  shop_id     uuid not null references shops(id),
  kind        text not null check (kind ~ '^[a-z0-9_.]{1,40}$'),
  title       text not null check (char_length(title) between 1 and 120),
  body        text not null check (char_length(body) between 1 and 500),
  data        jsonb not null default '{}'::jsonb,           -- chuyển vào FCM data (để app mở đúng màn)
  created_at  timestamptz not null default now(),
  sent_at     timestamptz,
  sent_count  integer,
  error       text
);
create index if not exists owner_notifications_shop_idx on owner_notifications (shop_id, created_at desc);
create index if not exists owner_notifications_pending_idx on owner_notifications (created_at) where sent_at is null;

-- Đăng ký / cập nhật token của thiết bị đang đăng nhập.
create or replace function register_fcm_token(p_token text, p_platform text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_uid      uuid := auth.uid();
  v_token    text := btrim(p_token);
  v_platform text := lower(btrim(coalesce(p_platform, 'other')));
begin
  if v_uid is null then raise exception 'NOT_LOGGED_IN'; end if;
  if v_token is null or char_length(v_token) not between 20 and 4096 then raise exception 'INPUT_INVALID'; end if;
  if v_platform not in ('android', 'ios', 'web', 'other') then v_platform := 'other'; end if;
  insert into device_tokens (token, user_id, platform)
  values (v_token, v_uid, v_platform)
  on conflict (token) do update
    set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
end $$;

-- Gỡ token khi đăng xuất (chỉ gỡ được token của chính mình).
create or replace function unregister_fcm_token(p_token text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_LOGGED_IN'; end if;
  delete from device_tokens where token = btrim(p_token) and user_id = auth.uid();
end $$;

-- Thêm một thông báo vào hàng đợi. Không bao giờ làm hỏng nghiệp vụ gọi nó (đóng ca, hủy bill...).
create or replace function _queue_owner_notification(
  p_shop uuid, p_kind text, p_title text, p_body text, p_data jsonb default '{}'::jsonb
) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into owner_notifications (shop_id, kind, title, body, data)
  values (p_shop, p_kind, left(p_title, 120), left(p_body, 500),
          coalesce(p_data, '{}'::jsonb) || jsonb_build_object('kind', p_kind, 'shop_id', p_shop));
exception when others then
  raise warning 'Fore: không xếp được thông báo % cho quán %: %', p_kind, p_shop, sqlerrm;
end $$;

-- Tên + vai trò của một thành viên (để viết lời thông báo).
create or replace function _staff_label(p_staff uuid) returns table (full_name text, is_owner boolean)
language sql stable security definer set search_path = public as $$
  select s.full_name, s.role = 'owner' from staff s where s.id = p_staff
$$;

-- Nhân viên đóng ca (chủ tự đóng thì không cần báo cho chính mình).
create or replace function _notify_shift_closed() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text; v_owner boolean;
begin
  if new.status = 'closed' and old.status is distinct from 'closed' then
    select l.full_name, l.is_owner into v_name, v_owner from _staff_label(new.closed_by) l;
    if not coalesce(v_owner, false) then
      perform _queue_owner_notification(new.shop_id, 'shift_closed', 'Ca vừa đóng',
        coalesce(v_name, 'Nhân viên') || ' đã đóng ca. Mở Fore để xem đối soát.',
        jsonb_build_object('shift_id', new.id));
    end if;
  end if;
  return new;
end $$;

-- Hủy bill ĐÃ THU TIỀN (luôn báo: là tín hiệu cần chú ý, kể cả khi chủ duyệt bằng PIN).
create or replace function _notify_paid_bill_cancelled() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text;
begin
  if old.status = 'paid' and new.status = 'cancelled' then
    select l.full_name into v_name from _staff_label(new.cancelled_by) l;
    perform _queue_owner_notification(new.shop_id, 'paid_bill_cancelled', 'Bill đã thu bị hủy',
      'Bill #' || new.bill_no || ' (' || coalesce(new.total_amount, 0) || 'đ) bị hủy bởi '
        || coalesce(v_name, 'nhân viên') || '. Lý do: ' || coalesce(new.cancel_reason, '-'),
      jsonb_build_object('bill_id', new.id));
  end if;
  return new;
end $$;

-- Nhân viên gửi yêu cầu sửa phiếu kho / hao hụt.
create or replace function _notify_inventory_request() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text;
begin
  select l.full_name into v_name from _staff_label(new.created_by) l;
  perform _queue_owner_notification(new.shop_id, 'inventory_request', 'Yêu cầu sửa kho',
    coalesce(v_name, 'Nhân viên') || ': ' || new.note,
    jsonb_build_object('request_id', new.id, 'request_kind', new.kind));
  return new;
end $$;

-- Nhân viên tự vào quán bằng mã quán (join_shop_by_code ghi audit_log 'join_by_code').
create or replace function _notify_staff_joined() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_name text;
begin
  if new.action = 'join_by_code' then
    select l.full_name into v_name from _staff_label(new.entity_id) l;
    perform _queue_owner_notification(new.shop_id, 'staff_joined', 'Nhân viên mới vào quán',
      coalesce(v_name, 'Một nhân viên') || ' vừa nhập mã quán và tham gia quán. Mở Fore để xem hoặc gỡ nếu không quen.',
      jsonb_build_object('staff_id', new.entity_id));
  end if;
  return new;
end $$;

drop trigger if exists notify_staff_joined on audit_log;
create trigger notify_staff_joined after insert on audit_log
  for each row when (new.action = 'join_by_code') execute function _notify_staff_joined();

drop trigger if exists notify_shift_closed on shifts;
create trigger notify_shift_closed after update of status on shifts
  for each row execute function _notify_shift_closed();
drop trigger if exists notify_paid_bill_cancelled on bills;
create trigger notify_paid_bill_cancelled after update of status on bills
  for each row execute function _notify_paid_bill_cancelled();
drop trigger if exists notify_inventory_request on inventory_requests;
create trigger notify_inventory_request after insert on inventory_requests
  for each row execute function _notify_inventory_request();

-- RLS: người dùng chỉ thấy token của mình (ghi qua RPC); chủ đọc thông báo của quán đang chọn.
-- Edge Function dùng service_role nên bỏ qua RLS.
alter table device_tokens       enable row level security;
alter table owner_notifications enable row level security;
revoke all on device_tokens, owner_notifications from public, anon, authenticated;

grant select on device_tokens to authenticated;
drop policy if exists device_tokens_read_own on device_tokens;
create policy device_tokens_read_own on device_tokens for select to authenticated
  using (user_id = (select auth.uid()));

grant select on owner_notifications to authenticated;
drop policy if exists owner_notifications_owner_read on owner_notifications;
create policy owner_notifications_owner_read on owner_notifications for select to authenticated
  using (shop_id = (select app_shop_id()) and (select app_is_owner()));

revoke all on function _queue_owner_notification(uuid, text, text, text, jsonb), _staff_label(uuid),
  _notify_shift_closed(), _notify_paid_bill_cancelled(), _notify_inventory_request(), _notify_staff_joined()
  from public, anon, authenticated;
revoke all on function register_fcm_token(text, text), unregister_fcm_token(text) from public, anon;
grant execute on function register_fcm_token(text, text), unregister_fcm_token(text) to authenticated;

-- Tạo nội dung tóm tắt cuối ngày cho một quán (doanh thu, số bill, ca chưa xử lý, nguyên liệu sắp hết/âm kho).
create or replace function _build_daily_brief_body(p_shop uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare
  v_start     timestamptz;
  v_rev       bigint;
  v_bills     integer;
  v_unhandled integer;
  v_low       integer;
begin
  v_start := (date_trunc('day', (now() at time zone 'Asia/Ho_Chi_Minh') - interval '6 hours')
              + interval '6 hours') at time zone 'Asia/Ho_Chi_Minh';
  select coalesce(sum(b.total_amount), 0)::bigint, count(*)::integer
    into v_rev, v_bills
    from bills b
   where b.shop_id = p_shop and b.status = 'paid' and b.paid_at >= v_start;

  select count(*)::integer into v_unhandled
    from shifts s
    left join owner_shift_reviews rv on rv.shop_id = s.shop_id and rv.shift_id = s.id
   where s.shop_id = p_shop and s.status = 'closed'
     and s.opened_at >= now() - interval '7 days'
     and not coalesce(rv.handled, false);

  select count(*)::integer into v_low
    from ingredients i
    join _inv_stock_all(p_shop) st on st.ingredient_id = i.id
   where i.shop_id = p_shop and i.active
     and (st.stock <= 0 or (i.min_stock_qty > 0 and st.stock <= i.min_stock_qty));

  return 'Doanh thu hôm nay ' || v_rev || 'đ (' || v_bills || ' bill). '
    || v_unhandled || ' ca chưa xử lý, ' || v_low || ' nguyên liệu sắp hết/âm kho.';
end $$;
revoke all on function _build_daily_brief_body(uuid) from public, anon, authenticated;

-- Chủ quán bấm gửi ngay bản tin tổng kết hôm nay qua hàng đợi push (owner_notifications -> send-owner-push).
create or replace function assistant_send_daily_brief() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_shop uuid := app_shop_id();
  v_body text;
begin
  if v_shop is null or not app_is_owner() then raise exception 'OWNER_ONLY'; end if;
  v_body := _build_daily_brief_body(v_shop);
  perform _queue_owner_notification(
    v_shop,
    'daily_brief',
    'Tổng kết cuối ngày',
    v_body,
    jsonb_build_object('source', 'tong_quan')
  );
  return jsonb_build_object('queued', true, 'title', 'Tổng kết cuối ngày', 'body', v_body);
end $$;
revoke all on function assistant_send_daily_brief() from public, anon;
grant execute on function assistant_send_daily_brief() to authenticated;

-- Hàm cho lịch chạy cuối ngày (pg_cron): xếp thông báo daily_brief cho các quán hoạt động trong 24h qua (1 lần/ngày).
create or replace function assistant_queue_all_daily_briefs() returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_start timestamptz;
  v_count integer := 0;
  r       record;
begin
  v_start := (date_trunc('day', (now() at time zone 'Asia/Ho_Chi_Minh') - interval '6 hours')
              + interval '6 hours') at time zone 'Asia/Ho_Chi_Minh';
  for r in
    select sh.id
      from shops sh
     where (
       exists (select 1 from bills b where b.shop_id = sh.id and b.opened_at >= now() - interval '24 hours')
       or exists (select 1 from shifts s where s.shop_id = sh.id and s.opened_at >= now() - interval '24 hours')
     )
     and not exists (
       select 1 from owner_notifications n
        where n.shop_id = sh.id and n.kind = 'daily_brief' and n.created_at >= v_start
     )
  loop
    perform _queue_owner_notification(
      r.id,
      'daily_brief',
      'Tổng kết cuối ngày',
      _build_daily_brief_body(r.id),
      jsonb_build_object('source', 'tong_quan')
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;
revoke all on function assistant_queue_all_daily_briefs() from public, anon, authenticated;
