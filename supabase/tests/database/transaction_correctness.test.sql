begin;

select plan(17);

insert into public.stores (id, name, currency, timezone)
values ('40000000-0000-0000-0000-000000000001', 'M40 Transaction Store', 'ETB', 'Africa/Nairobi')
on conflict (id) do nothing;

insert into auth.users (id, email, raw_user_meta_data)
values ('40001111-1111-4111-8111-111111111111', 'm40-owner@example.test', '{}'::jsonb)
on conflict (id) do nothing;

insert into public.profiles (id, store_id, full_name, role)
values ('40001111-1111-4111-8111-111111111111', '40000000-0000-0000-0000-000000000001', 'M40 Owner', 'owner')
on conflict (id) do nothing;

insert into public.products (
  id, store_id, name, unit, buying_price, selling_price,
  minimum_selling_price, current_stock, minimum_stock
) values
  ('40002222-2222-4222-8222-222222222222', '40000000-0000-0000-0000-000000000001', 'M40 Exact Product', 'piece', 60, 100, 90, 20, 1),
  ('40003333-3333-4333-8333-333333333333', '40000000-0000-0000-0000-000000000001', 'M40 Credit Product', 'piece', 600, 1000, 900, 5, 1)
on conflict (id) do nothing;

insert into public.customers (id, store_id, name, credit_days)
values ('40004444-4444-4444-8444-444444444444', '40000000-0000-0000-0000-000000000001', 'M40 Customer', 30)
on conflict (id) do nothing;

select set_config('request.jwt.claim.sub', '40001111-1111-4111-8111-111111111111', true);
set local role authenticated;

-- Exact cents: a one-cent short payment is rejected, not tolerated.
select throws_ok(
  $$select public.create_cash_sale_v2(
    null,
    '[{"product_id":"40002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":99.99}]'::jsonb,
    0, null, 'm40-one-cent-mismatch')$$,
  'P0001', null,
  'one-cent payment mismatch is rejected'
);

-- A discount is allocated to sale lines in cents and a full return restores
-- the discounted line value exactly.
select lives_ok(
  $$select public.create_cash_sale_v2(
    null,
    '[{"product_id":"40002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":90.00}]'::jsonb,
    10.00, null, 'm40-discount-sale')$$,
  'discounted sale commits with exact cents'
);

select lives_ok(
  $$select public.record_return_v2(
    (select id from public.sales where invoice_no is not null and notes is null order by created_at desc limit 1),
    jsonb_build_array(jsonb_build_object(
      'sale_item_id', (select si.id from public.sale_items si join public.sales s on s.id=si.sale_id order by s.created_at desc limit 1),
      'quantity', 1
    )),
    'cash', 'M40 discounted full return', 'm40-discount-return')$$,
  'discounted full return commits atomically'
);

select is(
  (select refund_amount from public.returns where return_no is not null order by created_at desc limit 1),
  90.00::numeric,
  'discounted full return refunds exactly the discounted sale value'
);

select is(
  (select current_stock from public.products where id = '40002222-2222-4222-8222-222222222222'),
  20.00::numeric,
  'full return posts stock movement and restores stock'
);

-- Credit sale lifecycle: ETB 1,000 invoice, ETB 400 collected, ETB 600
-- outstanding, then a full return splits the eligible value correctly.
select lives_ok(
  $$select public.request_credit_sale_v2(
    '40004444-4444-4444-8444-444444444444',
    '[{"product_id":"40003333-3333-4333-8333-333333333333","quantity":1}]'::jsonb,
    'M40 credit test', 0, null, 'm40-credit-request')$$,
  'credit sale request commits'
);

select lives_ok(
  $$select public.decide_approval_request(
    (select id from public.approval_requests where reference_id = (select id from public.sales where invoice_no is not null order by created_at desc limit 1)),
    'approved', 'M40 test approval')$$,
  'credit sale approval commits'
);

select lives_ok(
  $$select public.record_customer_payment_v2(
    '40004444-4444-4444-8444-444444444444', 400.00, 'cash', null, 'M40 collected', 'm40-credit-payment')$$,
  'ETB 400 credit payment commits'
);

select is(
  (select balance_amount from public.sales where sale_type = 'credit' order by created_at desc limit 1),
  600.00::numeric,
  'ETB 1,000 credit sale has ETB 600 outstanding after ETB 400 payment'
);

select lives_ok(
  $$select public.record_return_v2(
    (select id from public.sales where sale_type = 'credit' order by created_at desc limit 1),
    jsonb_build_array(jsonb_build_object(
      'sale_item_id', (select si.id from public.sale_items si join public.sales s on s.id=si.sale_id where s.sale_type='credit' order by s.created_at desc limit 1),
      'quantity', 1
    )),
    'cash', 'M40 full credit return', 'm40-credit-return')$$,
  'full partially-paid credit return commits'
);

select is(
  (select cash_refund_amount from public.returns where reason = 'M40 full credit return'),
  400.00::numeric,
  'full credit return refunds only the amount actually collected'
);

select is(
  (select credit_adjustment_amount from public.returns where reason = 'M40 full credit return'),
  600.00::numeric,
  'full credit return removes the unpaid balance'
);

select is(
  (select balance_amount from public.sales where sale_type = 'credit' order by created_at desc limit 1),
  0.00::numeric,
  'full credit return leaves no outstanding balance'
);

-- Idempotency survives the caller losing/restarting its in-memory state.
select is(
  public.create_cash_sale_v2(
    null,
    '[{"product_id":"40002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":100.00}]'::jsonb,
    0, null, 'm40-restart-after-commit'
  ),
  public.create_cash_sale_v2(
    null,
    '[{"product_id":"40002222-2222-4222-8222-222222222222","quantity":1}]'::jsonb,
    '[{"payment_method":"cash","amount":100.00}]'::jsonb,
    0, null, 'm40-restart-after-commit'
  ),
  'retrying the same committed checkout returns the original sale id'
);

select is(
  (select count(*)::integer from public.sales where invoice_no is not null and total_amount = 100.00),
  1,
  'retrying the committed checkout does not create a duplicate sale'
);

-- Store timezone, not UTC truncation, defines a business date at midnight.
reset role;
select is(
  private.store_business_date('40000000-0000-0000-0000-000000000001', timestamptz '2026-12-20 07:30:00+00'),
  '2026-12-20'::date,
  'Africa/Nairobi business date is used for a store-local timestamp'
);
update public.stores set timezone = 'America/Los_Angeles' where id = '40000000-0000-0000-0000-000000000001';
select is(
  private.store_business_date('40000000-0000-0000-0000-000000000001', timestamptz '2026-12-20 07:30:00+00'),
  '2026-12-19'::date,
  'closing date across store midnight follows the store timezone'
);

reset role;
select * from finish();
rollback;
