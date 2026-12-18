begin;

select plan(17);

-- Isolated fixture data. Rolled back at end of test run.
insert into public.stores (id, name, currency)
values
  ('39010000-0000-0000-0000-000000000001', 'M39 Store A', 'ETB'),
  ('39010000-0000-0000-0000-000000000002', 'M39 Store B', 'ETB')
on conflict (id) do nothing;

insert into auth.users (id, email, raw_user_meta_data)
values
  ('39011111-1111-4111-8111-111111111111', 'm39admin@local.dhisme.pos', '{}'::jsonb),
  ('39011111-2222-4222-8222-222222222222', 'm39-owner-a@example.test', '{}'::jsonb),
  ('39011111-3333-4333-8333-333333333333', 'm39-seller-a@example.test', '{}'::jsonb),
  ('39011111-4444-4444-8444-444444444444', 'm39-owner-b@example.test', '{}'::jsonb)
on conflict (id) do nothing;

insert into public.profiles (id, store_id, full_name, role, username)
values
  ('39011111-1111-4111-8111-111111111111', '39010000-0000-0000-0000-000000000001', 'M39 Super Admin', 'super_admin', 'm39admin'),
  ('39011111-2222-4222-8222-222222222222', '39010000-0000-0000-0000-000000000001', 'M39 Owner A', 'owner', null),
  ('39011111-3333-4333-8333-333333333333', '39010000-0000-0000-0000-000000000001', 'M39 Seller A', 'seller', null),
  ('39011111-4444-4444-8444-444444444444', '39010000-0000-0000-0000-000000000002', 'M39 Owner B', 'owner', null)
on conflict (id) do nothing;

-- ─── 1-3. Username constraints (format + case-insensitive uniqueness) ────────
select throws_ok(
  $$insert into auth.users (id, email) values ('39011111-5555-4555-8555-555555555555', 'm39-dup@example.test');
    insert into public.profiles (id, store_id, full_name, role, username)
    values ('39011111-5555-4555-8555-555555555555', '39010000-0000-0000-0000-000000000001', 'Dup', 'seller', 'm39admin')$$,
  '23505', null,
  '1. duplicate username is rejected'
);

select throws_ok(
  $$update public.profiles set username = 'Bad@Name' where id = '39011111-3333-4333-8333-333333333333'$$,
  '23514', null,
  '2. username containing uppercase or @ is rejected by check constraint'
);

select throws_ok(
  $$update public.profiles set username = 'ab' where id = '39011111-3333-4333-8333-333333333333'$$,
  '23514', null,
  '3. username shorter than 3 characters is rejected'
);

-- ─── 4-5. revoke_user_sessions privilege checks ─────────────────────────────
select ok(
  not has_function_privilege('authenticated', 'public.revoke_user_sessions(uuid)', 'EXECUTE'),
  '4. revoke_user_sessions is NOT executable by authenticated'
);

select ok(
  not has_function_privilege('anon', 'public.revoke_user_sessions(uuid)', 'EXECUTE'),
  '5. revoke_user_sessions is NOT executable by anon'
);

select ok(
  has_function_privilege('service_role', 'public.revoke_user_sessions(uuid)', 'EXECUTE'),
  '6. revoke_user_sessions IS executable by service_role'
);

-- ─── 7-11. Owner cannot escalate or modify super_admin ──────────────────────
select set_config('request.jwt.claim.sub', '39011111-2222-4222-8222-222222222222', true);
set local role authenticated;

select throws_ok(
  $$update public.profiles set role = 'super_admin' where id = '39011111-3333-4333-8333-333333333333'$$,
  null, null,
  '7. owner cannot promote a seller to super_admin'
);

select throws_ok(
  $$update public.profiles set role = 'super_admin' where id = '39011111-2222-4222-8222-222222222222'$$,
  null, null,
  '8. owner cannot promote self to super_admin'
);

select is_empty(
  $$update public.profiles set is_active = false where id = '39011111-1111-4111-8111-111111111111' returning id$$,
  '9. owner cannot deactivate a super_admin sharing the same store_id'
);

select throws_ok(
  $$update public.profiles set store_id = '39010000-0000-0000-0000-000000000002' where id = '39011111-3333-4333-8333-333333333333'$$,
  null, null,
  '10. owner cannot move a profile to another store'
);

select throws_ok(
  $$update public.profiles set username = 'hijack' where id = '39011111-3333-4333-8333-333333333333'$$,
  'P0001', 'Cannot change profile username via client update',
  '11. owner cannot change profile username via client update'
);

-- Owner CAN still perform legitimate updates on sellers in own store.
select lives_ok(
  $$update public.profiles set role = 'manager' where id = '39011111-3333-4333-8333-333333333333'$$,
  '12. owner can still promote a same-store seller to manager'
);

reset role;

-- Owner A cannot read Store B profiles.
select set_config('request.jwt.claim.sub', '39011111-2222-4222-8222-222222222222', true);
set local role authenticated;

select results_eq(
  $$select count(*) from public.profiles where id = '39011111-4444-4444-8444-444444444444'$$,
  ARRAY[0::bigint],
  '13. owner A cannot read Store B profiles'
);

reset role;

-- ─── 14-17. super_admin cross-store read & get_my_profile_v2 ────────────────
select set_config('request.jwt.claim.sub', '39011111-1111-4111-8111-111111111111', true);
set local role authenticated;

select results_eq(
  $$select count(*) from public.profiles where id in (
    '39011111-1111-4111-8111-111111111111',
    '39011111-2222-4222-8222-222222222222',
    '39011111-3333-4333-8333-333333333333',
    '39011111-4444-4444-8444-444444444444'
  )$$,
  ARRAY[4::bigint],
  '14. super_admin can read profiles across all stores'
);

select results_eq(
  $$select count(*) from public.stores where id in (
    '39010000-0000-0000-0000-000000000001',
    '39010000-0000-0000-0000-000000000002'
  )$$,
  ARRAY[2::bigint],
  '15. super_admin can read all stores'
);

select results_eq(
  $$select (public.get_my_profile_v2()->>'role') || ':' || coalesce(public.get_my_profile_v2()->>'username', '')$$,
  ARRAY['super_admin:m39admin'::text],
  '16. get_my_profile_v2 returns role and username for super_admin'
);

-- super_admin cannot create store invites (owner-only business RPC stays owner-only).
select throws_ok(
  $$select public.create_store_invite('seller')$$,
  'P0001', 'Only owners can create invite codes',
  '17. super_admin cannot call owner-only create_store_invite RPC'
);

reset role;

select * from finish();
rollback;
