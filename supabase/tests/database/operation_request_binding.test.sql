begin;

select plan(28);

insert into public.stores (id, name, currency, timezone)
values ('42000000-0000-0000-0000-000000000001', 'M42 Binding Store', 'ETB', 'Africa/Nairobi')
on conflict (id) do nothing;

insert into auth.users (id, email, raw_user_meta_data) values
  ('42001111-1111-4111-8111-111111111111', 'm42-seller@example.test', '{}'::jsonb),
  ('42005555-5555-4555-8555-555555555555', 'm42-seller2@example.test', '{}'::jsonb),
  ('42006666-6666-4666-8666-666666666666', 'm42-manager@example.test', '{}'::jsonb)
on conflict (id) do nothing;

insert into public.profiles (id, store_id, full_name, role) values
  ('42001111-1111-4111-8111-111111111111', '42000000-0000-0000-0000-000000000001', 'M42 Seller', 'seller'),
  ('42005555-5555-4555-8555-555555555555', '42000000-0000-0000-0000-000000000001', 'M42 Seller Two', 'seller'),
  ('42006666-6666-4666-8666-666666666666', '42000000-0000-0000-0000-000000000001', 'M42 Manager', 'manager')
on conflict (id) do nothing;

insert into public.products (
  id, store_id, name, unit, buying_price, selling_price,
  minimum_selling_price, current_stock, minimum_stock
) values
  ('42002222-2222-4222-8222-222222222222', '42000000-0000-0000-0000-000000000001', 'M42 Cement', 'bag', 60, 100, 90, 20, 1),
  ('42003333-3333-4333-8333-333333333333', '42000000-0000-0000-0000-000000000001', 'M42 Rebar', 'piece', 10, 33.33, 30, 2, 1)
on conflict (id) do nothing;

insert into public.customers (id, store_id, name, credit_days)
values ('42004444-4444-4444-8444-444444444444', '42000000-0000-0000-0000-000000000001', 'M42 Customer', 30)
on conflict (id) do nothing;

select set_config('request.jwt.claim.sub', '42001111-1111-4111-8111-111111111111', true);
set local role authenticated;

-- Mixed payment, exact cents: 2 x 100 + 1 x 33.33 = 233.33, split 100.00 / 100.00 / 33.33.
create temp table m42_first on commit drop as
select public.create_cash_sale_v2(
  null,
  '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":2},
    {"product_id":"42003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
  '[{"payment_method":"cash","amount":"100.00"},
    {"payment_method":"bank","amount":"100.00"},
    {"payment_method":"mobile_money","amount":"33.33"}]'::jsonb,
  0, null, 'm42-mixed-sale-key') as sale_id;

select isnt((select sale_id from m42_first), null, 'mixed-payment sale commits');

select is(
  public.create_cash_sale_v2(
    null,
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":2},
      {"product_id":"42003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":"100.00"},
      {"payment_method":"bank","amount":"100.00"},
      {"payment_method":"mobile_money","amount":"33.33"}]'::jsonb,
    0, null, 'm42-mixed-sale-key'),
  (select sale_id from m42_first),
  'identical retry returns the original sale'
);

select is(
  public.create_cash_sale_v2(
    null,
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":2.0},
      {"product_id":"42003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":100},
      {"payment_method":"bank","amount":"100"},
      {"payment_method":"mobile_money","amount":33.33,"reference_no":"  "}]'::jsonb,
    0.00, null, '  m42-mixed-sale-key  '),
  (select sale_id from m42_first),
  'retry with equivalent number formatting returns the original sale'
);

reset role;

select is((select count(*)::int from public.sales where id = (select sale_id from m42_first)), 1,
  'exactly one sale exists for the key');
select is((select count(*)::int from public.operation_idempotency
           where store_id = '42000000-0000-0000-0000-000000000001'
             and idempotency_key = 'm42-mixed-sale-key'), 1,
  'exactly one guard row exists for the key');
select is((select current_stock from public.products where id = '42002222-2222-4222-8222-222222222222'),
  18.00::numeric, 'cement stock deducted once');
select is((select current_stock from public.products where id = '42003333-3333-4333-8333-333333333333'),
  1.00::numeric, 'rebar stock deducted once');
select is((select total_amount from public.sales where id = (select sale_id from m42_first)),
  233.33::numeric, 'sale total is exact to the cent');
select results_eq(
  $$select payment_method::text, amount from public.payments
    where sale_id = (select sale_id from m42_first) order by payment_method$$,
  $$values ('bank'::text, 100.00::numeric), ('cash', 100.00), ('mobile_money', 33.33)$$,
  'the original payment split is recorded once'
);
select is((select count(*)::int from public.cash_ledger l join public.payments p on p.id = l.source_id
           where p.sale_id = (select sale_id from m42_first) and l.source_type = 'sale_payment'),
  3, 'one ledger entry per payment line');
select ok((select request_payload is not null from public.operation_idempotency
           where idempotency_key = 'm42-mixed-sale-key'),
  'the request is bound to the guard row');

set local role authenticated;

select throws_ok(
  $$select public.create_cash_sale_v2(
    null,
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":2},
      {"product_id":"42003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":"200.00"},
      {"payment_method":"mobile_money","amount":"33.33"}]'::jsonb,
    0, null, 'm42-mixed-sale-key')$$,
  'P0001', 'This retry does not match the original request for this operation key.',
  'a changed payment split with a reused key is rejected'
);

select throws_ok(
  $$select public.create_cash_sale_v2(
    null,
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":"100.00"}]'::jsonb,
    0, null, 'm42-mixed-sale-key')$$,
  'P0001', 'This retry does not match the original request for this operation key.',
  'a changed cart with a reused key is rejected'
);

select throws_ok(
  $$select public.create_cash_sale_v2(
    '42004444-4444-4444-8444-444444444444',
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":2},
      {"product_id":"42003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":"100.00"},
      {"payment_method":"bank","amount":"100.00"},
      {"payment_method":"mobile_money","amount":"33.33"}]'::jsonb,
    0, null, 'm42-mixed-sale-key')$$,
  'P0001', 'This retry does not match the original request for this operation key.',
  'a changed customer with a reused key is rejected'
);

select set_config('request.jwt.claim.sub', '42005555-5555-4555-8555-555555555555', true);
select throws_ok(
  $$select public.create_cash_sale_v2(
    null,
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":2},
      {"product_id":"42003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":"100.00"},
      {"payment_method":"bank","amount":"100.00"},
      {"payment_method":"mobile_money","amount":"33.33"}]'::jsonb,
    0, null, 'm42-mixed-sale-key')$$,
  'P0001', 'This retry does not match the original request for this operation key.',
  'another user cannot replay a key'
);
select set_config('request.jwt.claim.sub', '42001111-1111-4111-8111-111111111111', true);

reset role;
select is((select current_stock from public.products where id = '42002222-2222-4222-8222-222222222222'),
  18.00::numeric, 'rejected retries do not move stock');
select is((select count(*)::int from public.sales where store_id = '42000000-0000-0000-0000-000000000001'),
  1, 'rejected retries do not create sales');
set local role authenticated;

-- A clear refusal rolls back the claim, so the key is not burned.
select throws_ok(
  $$select public.create_cash_sale_v2(
    null,
    '[{"product_id":"42003333-3333-4333-8333-333333333333","quantity":5}]'::jsonb,
    '[{"payment_method":"cash","amount":"166.65"}]'::jsonb,
    0, null, 'm42-refused-then-fixed')$$,
  'P0001', null,
  'insufficient stock is refused'
);
select lives_ok(
  $$select public.create_cash_sale_v2(
    null,
    '[{"product_id":"42003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":"33.33"}]'::jsonb,
    0, null, 'm42-refused-then-fixed')$$,
  'after a refusal the same key can carry the corrected request'
);

-- Credit request binding.
create temp table m42_credit on commit drop as
select public.request_credit_sale_v2(
  '42004444-4444-4444-8444-444444444444',
  '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
  'M42 builder credit', 0, null, 'm42-credit-key') as request_id;
select isnt((select request_id from m42_credit), null, 'credit request is created');
select is(
  public.request_credit_sale_v2(
    '42004444-4444-4444-8444-444444444444',
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
    'M42 builder credit', 0, null, 'm42-credit-key'),
  (select request_id from m42_credit),
  'identical credit retry returns the original request'
);
select throws_ok(
  $$select public.request_credit_sale_v2(
    '42004444-4444-4444-8444-444444444444',
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":3}]'::jsonb,
    'M42 builder credit', 0, null, 'm42-credit-key')$$,
  'P0001', 'This retry does not match the original request for this operation key.',
  'a changed credit request with a reused key is rejected'
);

-- Return binding (returns are owner/manager only).
select set_config('request.jwt.claim.sub', '42006666-6666-4666-8666-666666666666', true);
select lives_ok(
  $$select public.record_return_v2(
    (select sale_id from m42_first),
    jsonb_build_array(jsonb_build_object(
      'sale_item_id', (select id from public.sale_items
                       where sale_id = (select sale_id from m42_first)
                         and product_id = '42002222-2222-4222-8222-222222222222'),
      'quantity', 1)),
    'cash', 'M42 damaged bag', 'm42-return-key')$$,
  'return is recorded'
);
select throws_ok(
  $$select public.record_return_v2(
    (select sale_id from m42_first),
    jsonb_build_array(jsonb_build_object(
      'sale_item_id', (select id from public.sale_items
                       where sale_id = (select sale_id from m42_first)
                         and product_id = '42002222-2222-4222-8222-222222222222'),
      'quantity', 2)),
    'cash', 'M42 damaged bag', 'm42-return-key')$$,
  'P0001', 'This retry does not match the original request for this operation key.',
  'a changed return with a reused key is rejected'
);
select set_config('request.jwt.claim.sub', '42001111-1111-4111-8111-111111111111', true);

reset role;

-- Guard rows from before migration 042 have no bound request and keep replaying.
insert into public.operation_idempotency (store_id, operation_type, idempotency_key, result_id, created_by)
values ('42000000-0000-0000-0000-000000000001', 'cash_sale', 'm42-legacy-key',
        (select sale_id from m42_first), '42001111-1111-4111-8111-111111111111');
set local role authenticated;
select is(
  public.create_cash_sale_v2(
    null,
    '[{"product_id":"42002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":"100.00"}]'::jsonb,
    0, null, 'm42-legacy-key'),
  (select sale_id from m42_first),
  'a pre-042 guard row keeps its original replay behaviour'
);
reset role;
select ok((select request_payload is null from public.operation_idempotency where idempotency_key = 'm42-legacy-key'),
  'a pre-042 guard row is not rebound by a replay');

select ok(not has_function_privilege('authenticated',
  'private.create_cash_sale_v2_core(uuid, jsonb, jsonb, numeric, text, text)', 'execute'),
  'authenticated cannot bypass the guard via the cash sale core');
select ok(not has_function_privilege('authenticated',
  'private.bind_operation_request(uuid, text, text, boolean, jsonb)', 'execute'),
  'authenticated cannot call the binding helper');

select * from finish();
rollback;
