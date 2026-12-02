-- Regression for owner_profit_summary and assistant_take_quota (trợ lý Hỏi Fore).
\set ON_ERROR_STOP on
truncate shops, user_settings, shop_invites, staff cascade;
delete from events;
delete from app_config where key = 'assistant_daily_limit';
delete from auth.users;
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data)
values
  ('00000000-0000-0000-0000-0000000000a9', 'ai-owner@test.vn', now(), '{"account_kind":"owner"}'),
  ('00000000-0000-0000-0000-0000000000b9', 'ai-staff@test.vn', now(), '{"account_kind":"staff"}');

do $test$
declare
  v_owner constant text := '00000000-0000-0000-0000-0000000000a9';
  v_staff_user constant text := '00000000-0000-0000-0000-0000000000b9';
  v_shop uuid;
  v_staff uuid;
  v_shift uuid;
  v_milk uuid;
  v_tea uuid;
  v_from timestamptz := now() - interval '3 hours';
  v_to timestamptz := now() + interval '1 hour';
  v_r jsonb;
  v_q jsonb;
begin
  perform set_config('request.jwt.claim.sub', v_owner, true);
  set local session authorization authenticated;
  v_shop := create_shop('Quán trợ lý test', 'Chủ QA');
  reset session authorization;

  select id into v_staff from staff where shop_id = v_shop and role = 'owner';
  insert into staff (shop_id, auth_user_id, full_name, role)
  values (v_shop, v_staff_user::uuid, 'Nhân viên QA', 'staff');
  insert into shifts (shop_id, opened_by, status, opened_at)
  values (v_shop, v_staff, 'open', now() - interval '5 hours')
  returning id into v_shift;
  insert into ingredients (shop_id, name, unit, unit_cost)
  values (v_shop, 'Sữa tươi', 'ml', 100) returning id into v_milk;
  insert into ingredients (shop_id, name, unit, unit_cost)
  values (v_shop, 'Trà', 'g', 40) returning id into v_tea;

  insert into bills (
    shop_id, shift_id, bill_type, status, opened_by, paid_by, paid_at,
    payment_method, total_amount
  ) values
    (v_shop, v_shift, 'take_away', 'paid', v_staff, v_staff, now() - interval '2 hours', 'cash', 30000),
    (v_shop, v_shift, 'take_away', 'paid', v_staff, v_staff, now() - interval '1 hour', 'transfer', 20000),
    -- ngoài khoảng: không tính
    (v_shop, v_shift, 'take_away', 'paid', v_staff, v_staff, now() - interval '4 hours', 'cash', 99000);
  -- bill chưa thanh toán: không tính
  insert into bills (shop_id, shift_id, bill_type, status, opened_by, total_amount)
  values (v_shop, v_shift, 'take_away', 'open', v_staff, 77000);

  insert into stock_ledger (shop_id, at, shift_id, ingredient_id, kind, qty_delta) values
    (v_shop, now() - interval '2 hours', v_shift, v_milk, 'sale', -200),
    (v_shop, now() - interval '1 hour', v_shift, v_tea, 'sale', -50),
    (v_shop, now() - interval '30 minutes', v_shift, v_milk, 'void_sale', 100),
    -- ngoài khoảng: không tính
    (v_shop, now() - interval '4 hours', v_shift, v_milk, 'sale', -999);

  perform set_config('request.jwt.claim.sub', v_owner, true);
  set local session authorization authenticated;
  v_r := owner_profit_summary(v_from, v_to);
  if (v_r->>'revenue')::bigint <> 50000
     or (v_r->>'cogs')::bigint <> 12000
     or (v_r->>'profit')::bigint <> 38000
     or v_r->>'status' <> 'ok'
     or v_r->'missing_cost' <> '[]'::jsonb
     or (v_r->>'bill_count')::int <> 2 then
    raise exception 'profit summary wrong: %', v_r;
  end if;
  reset session authorization;

  update ingredients set unit_cost = null where id = v_tea;

  perform set_config('request.jwt.claim.sub', v_owner, true);
  set local session authorization authenticated;
  v_r := owner_profit_summary(v_from, v_to);
  if v_r->>'status' <> 'unknown'
     or v_r->'profit' <> 'null'::jsonb
     or v_r->'cogs' <> 'null'::jsonb
     or jsonb_array_length(v_r->'missing_cost') <> 1
     or v_r->'missing_cost'->0->>'name' <> 'Trà'
     or (v_r->>'revenue')::bigint <> 50000 then
    raise exception 'profit summary with missing cost wrong: %', v_r;
  end if;

  begin
    perform owner_profit_summary(v_to, v_from);
    raise exception 'inverted range accepted';
  exception when others then
    if sqlerrm <> 'DATE_RANGE_INVALID' then raise; end if;
  end;
  begin
    perform owner_profit_summary(now() - interval '63 days', now());
    raise exception 'too long range accepted';
  exception when others then
    if sqlerrm <> 'DATE_RANGE_INVALID' then raise; end if;
  end;
  reset session authorization;

  insert into app_config (key, value) values ('assistant_daily_limit', '2'::jsonb);

  perform set_config('request.jwt.claim.sub', v_owner, true);
  set local session authorization authenticated;
  v_q := assistant_take_quota();
  if (v_q->>'allowed')::boolean is not true or (v_q->>'used')::int <> 1 or (v_q->>'limit')::int <> 2 then
    raise exception 'quota 1 wrong: %', v_q;
  end if;
  v_q := assistant_take_quota();
  if (v_q->>'allowed')::boolean is not true or (v_q->>'used')::int <> 2 then
    raise exception 'quota 2 wrong: %', v_q;
  end if;
  v_q := assistant_take_quota();
  if (v_q->>'allowed')::boolean is not false or (v_q->>'used')::int <> 2 then
    raise exception 'quota 3 wrong: %', v_q;
  end if;
  reset session authorization;

  perform set_config('request.jwt.claim.sub', v_staff_user, true);
  set local session authorization authenticated;
  begin
    perform owner_profit_summary(v_from, v_to);
    raise exception 'staff can read profit summary';
  exception when others then
    if sqlerrm <> 'OWNER_ONLY' then raise; end if;
  end;
  begin
    perform assistant_take_quota();
    raise exception 'staff can take assistant quota';
  exception when others then
    if sqlerrm <> 'OWNER_ONLY' then raise; end if;
  end;
  reset session authorization;
  raise notice 'ASSISTANT: PASS';
end
$test$;
