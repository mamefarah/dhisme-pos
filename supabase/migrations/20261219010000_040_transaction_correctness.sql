-- Dhisme POS 1.3 Stage 1: exact money, store business dates, and posting locks.
--
-- This migration is additive/redefinitional. Existing migrations remain the
-- source of truth for already-applied schema. All new mutations remain
-- transactional and idempotent.

-- Store-local business dates are required for tills and report snapshots.
alter table public.stores
  add column if not exists timezone text not null default 'Africa/Nairobi';

alter table public.sales
  add column if not exists business_date date;
alter table public.sales
  add column if not exists due_date date;

alter table public.cash_ledger
  add column if not exists business_date date;

alter table public.returns
  add column if not exists cash_refund_amount numeric(14,2) not null default 0;
alter table public.returns
  add column if not exists credit_adjustment_amount numeric(14,2) not null default 0;

alter table public.daily_cash_closings
  add column if not exists submitted_at timestamptz;

create table if not exists public.daily_cash_closing_corrections (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  closing_id uuid not null references public.daily_cash_closings(id),
  corrected_by uuid not null references public.profiles(id),
  reason text not null,
  old_status text not null,
  old_expected_cash numeric(14,2) not null,
  old_actual_cash numeric(14,2) not null,
  old_cash_difference numeric(14,2) not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_cash_ledger_business_date
  on public.cash_ledger(store_id, business_date, user_id);
create index if not exists idx_sales_business_date
  on public.sales(store_id, business_date, seller_id);
create index if not exists idx_closing_corrections_closing
  on public.daily_cash_closing_corrections(closing_id, created_at desc);

-- Backfill dates before making them mandatory. Historical timestamps are
-- interpreted in each store's configured timezone.
update public.sales s
set business_date = ((s.created_at at time zone coalesce(nullif(st.timezone, ''), 'Africa/Nairobi'))::date)
from public.stores st
where st.id = s.store_id and s.business_date is null;

update public.cash_ledger cl
set business_date = ((cl.occurred_at at time zone coalesce(nullif(st.timezone, ''), 'Africa/Nairobi'))::date)
from public.stores st
where st.id = cl.store_id and cl.business_date is null;

update public.daily_cash_closings c
set submitted_at = c.created_at
where c.submitted_at is null;

alter table public.sales alter column business_date set not null;
alter table public.cash_ledger alter column business_date set not null;

create or replace function private.store_business_date(
  p_store_id uuid,
  p_at timestamptz default now()
) returns date
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_timezone text;
begin
  select coalesce(nullif(s.timezone, ''), 'Africa/Nairobi')
    into v_timezone
  from public.stores s
  where s.id = p_store_id;
  if v_timezone is null then
    raise exception 'Store not found';
  end if;
  return (p_at at time zone v_timezone)::date;
end;
$$;

create or replace function private.set_financial_business_date()
returns trigger
language plpgsql
security definer
set search_path = public, private
as $$
begin
  if tg_table_name = 'sales' then
    new.business_date := private.store_business_date(new.store_id, coalesce(new.created_at, now()));
  elsif tg_table_name = 'cash_ledger' then
    new.business_date := private.store_business_date(new.store_id, coalesce(new.occurred_at, now()));
  end if;
  return new;
end;
$$;

drop trigger if exists trg_sales_business_date on public.sales;
create trigger trg_sales_business_date
before insert or update of store_id, created_at on public.sales
for each row execute function private.set_financial_business_date();

drop trigger if exists trg_cash_ledger_business_date on public.cash_ledger;
create trigger trg_cash_ledger_business_date
before insert or update of store_id, occurred_at on public.cash_ledger
for each row execute function private.set_financial_business_date();

-- A submitted or approved closing is a posting boundary for that cashier and
-- business date. Corrections must first go through the auditable reopen RPC.
create or replace function private.assert_business_date_open(
  p_store_id uuid,
  p_user_id uuid,
  p_at timestamptz default now()
) returns void
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_date date := private.store_business_date(p_store_id, p_at);
begin
  if exists (
    select 1
    from public.daily_cash_closings c
    where c.store_id = p_store_id
      and c.seller_id = p_user_id
      and c.closing_date = v_date
      and c.status in ('submitted', 'approved')
  ) then
    raise exception 'Cash closing for % is submitted; reopen it with an auditable correction before posting new transactions', v_date;
  end if;
end;
$$;

create or replace function private.guard_financial_posting()
returns trigger
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_user_id uuid;
  v_at timestamptz;
begin
  if current_setting('dhisme.allow_financial_correction', true) = 'on' then
    return new;
  end if;

  v_user_id := coalesce(
    case when tg_table_name = 'cash_ledger' then new.user_id end,
    case when tg_table_name = 'stock_movements' then new.created_by end,
    case when tg_table_name = 'sales' then new.seller_id end,
    auth.uid()
  );
  v_at := coalesce(
    case when tg_table_name = 'cash_ledger' then new.occurred_at end,
    case when tg_table_name = 'sales' then new.created_at end,
    case when tg_table_name = 'stock_movements' then new.created_at end,
    now()
  );
  if v_user_id is not null then
    perform private.assert_business_date_open(new.store_id, v_user_id, v_at);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_guard_cash_ledger_posting on public.cash_ledger;
create trigger trg_guard_cash_ledger_posting
before insert or update on public.cash_ledger
for each row execute function private.guard_financial_posting();

drop trigger if exists trg_guard_stock_movement_posting on public.stock_movements;
create trigger trg_guard_stock_movement_posting
before insert or update on public.stock_movements
for each row execute function private.guard_financial_posting();

drop trigger if exists trg_guard_sales_posting on public.sales;
create trigger trg_guard_sales_posting
before insert or update on public.sales
for each row execute function private.guard_financial_posting();

-- Reopen is the only supported correction path. It records the old closing
-- values before allowing a later posting for the same business date.
create or replace function public.reopen_daily_cash_closing_v2(
  p_closing_id uuid,
  p_reason text
) returns uuid
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_store_id uuid := public.current_user_store_id();
  v_role text := public.current_user_role();
  v_closing public.daily_cash_closings%rowtype;
  v_correction_id uuid := gen_random_uuid();
begin
  if v_role <> 'owner' then raise exception 'Only the owner can reopen a cash closing'; end if;
  if p_reason is null or length(trim(p_reason)) < 5 then
    raise exception 'A correction reason of at least 5 characters is required';
  end if;

  select * into v_closing
  from public.daily_cash_closings
  where id = p_closing_id and store_id = v_store_id
  for update;
  if not found then raise exception 'Closing not found'; end if;

  insert into public.daily_cash_closing_corrections(
    id, store_id, closing_id, corrected_by, reason, old_status,
    old_expected_cash, old_actual_cash, old_cash_difference
  ) values (
    v_correction_id, v_store_id, p_closing_id, auth.uid(), trim(p_reason),
    v_closing.status, v_closing.expected_cash, v_closing.actual_cash,
    v_closing.cash_difference
  );

  update public.daily_cash_closings
  set status = 'rejected', reviewed_by = auth.uid(), reviewed_at = now()
  where id = p_closing_id;

  perform public.log_action(
    'reopen_daily_cash_closing_v2', 'daily_cash_closings', p_closing_id,
    to_jsonb(v_closing),
    jsonb_build_object('reason', trim(p_reason), 'correction_id', v_correction_id)
  );
  return v_correction_id;
end;
$$;

-- Exact cents are enforced by the corrected cash-sale implementation. Line
-- totals are allocated in cents, with the final line receiving the remainder,
-- so sum(line totals) = invoice total exactly.
create or replace function public.create_cash_sale_v2(
  p_customer_id uuid,
  p_items jsonb,
  p_payments jsonb,
  p_discount numeric default 0,
  p_notes text default null,
  p_idempotency_key text default null
) returns uuid
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_store_id uuid := public.current_user_store_id();
  v_role text := public.current_user_role();
  v_sale_id uuid := gen_random_uuid();
  v_invoice text := public.new_invoice_no();
  v_subtotal numeric(14,2) := 0;
  v_total numeric(14,2);
  v_payment_total numeric(14,2) := 0;
  v_discount numeric(14,2) := round(coalesce(p_discount, 0), 2);
  v_discount_rate numeric;
  v_item jsonb;
  v_pay jsonb;
  v_product public.products%rowtype;
  v_qty numeric(14,2);
  v_line_gross numeric(14,2);
  v_line_net numeric(14,2);
  v_allocated_lines numeric(14,2) := 0;
  v_effective_unit numeric(14,4);
  v_method text;
  v_amount numeric(14,2);
  v_index integer := 0;
  v_item_count integer := 0;
  v_payment_count integer := 0;
  v_claim jsonb;
  v_guard_id uuid;
begin
  if v_store_id is null then raise exception 'User profile/store not found'; end if;
  if v_role not in ('owner','manager','seller') then raise exception 'Not allowed'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Sale items are required';
  end if;
  if p_payments is null or jsonb_typeof(p_payments) <> 'array' or jsonb_array_length(p_payments) = 0 then
    raise exception 'At least one payment is required';
  end if;
  if p_discount is null or p_discount <> v_discount or v_discount < 0 then
    raise exception 'Money amounts must have at most two decimal places';
  end if;

  v_claim := private.claim_operation(v_store_id, 'cash_sale', p_idempotency_key, auth.uid());
  if not (v_claim->>'claimed')::boolean then return (v_claim->>'result_id')::uuid; end if;
  v_guard_id := (v_claim->>'guard_id')::uuid;
  v_item_count := jsonb_array_length(p_items);

  if p_customer_id is not null and not exists (
    select 1 from public.customers
    where id = p_customer_id and store_id = v_store_id and is_active = true
  ) then
    raise exception 'Customer not found in this store';
  end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    if v_qty is null or v_qty <= 0 or v_qty <> round(v_qty, 2) then
      raise exception 'Quantity must be positive with at most two decimal places';
    end if;
    select * into v_product from public.products
    where id = (v_item->>'product_id')::uuid and store_id = v_store_id and is_active = true
    for update;
    if not found then raise exception 'Product not found'; end if;
    if v_product.current_stock < v_qty then raise exception 'Insufficient stock for %', v_product.name; end if;
    v_subtotal := v_subtotal + round(v_qty * v_product.selling_price, 2);
  end loop;

  if v_subtotal <= 0 or v_discount > v_subtotal then raise exception 'Invalid discount'; end if;
  v_total := round(v_subtotal - v_discount, 2);
  if v_total <= 0 then raise exception 'Zero-value sales are not allowed'; end if;
  v_discount_rate := v_discount / v_subtotal;
  if v_role = 'seller' and v_discount_rate > 0.02 then raise exception 'Seller discount exceeds the 2%% limit'; end if;
  if v_role = 'manager' and v_discount_rate > 0.05 then raise exception 'Manager discount exceeds the 5%% limit'; end if;

  for v_pay in select value from jsonb_array_elements(p_payments) loop
    v_method := v_pay->>'payment_method';
    v_amount := (v_pay->>'amount')::numeric;
    if v_amount is null or v_amount <= 0 or v_amount <> round(v_amount, 2) then
      raise exception 'Payment amounts must be positive exact cents';
    end if;
    if v_method not in ('cash','bank','mobile_money') then raise exception 'Invalid payment method'; end if;
    v_payment_total := v_payment_total + v_amount;
    v_payment_count := v_payment_count + 1;
  end loop;
  if v_payment_total <> v_total then
    raise exception 'Payment split (%) must equal sale total (%)', v_payment_total, v_total;
  end if;

  insert into public.sales(
    id, store_id, seller_id, customer_id, invoice_no, sale_type, subtotal, discount,
    total_amount, paid_amount, balance_amount, payment_status, approval_status,
    status, notes, payment_method, refunded_amount
  ) values (
    v_sale_id, v_store_id, auth.uid(), p_customer_id, v_invoice, 'cash',
    v_subtotal, v_discount, v_total, v_total, 0, 'paid', 'not_required',
    'completed', p_notes, case when v_payment_count > 1 then 'mixed' else p_payments->0->>'payment_method' end, 0
  );

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_index := v_index + 1;
    v_qty := (v_item->>'quantity')::numeric;
    select * into v_product from public.products
    where id = (v_item->>'product_id')::uuid and store_id = v_store_id for update;
    v_line_gross := round(v_qty * v_product.selling_price, 2);
    if v_index = v_item_count then
      v_line_net := v_total - v_allocated_lines;
    else
      v_line_net := round(v_line_gross * (v_total / v_subtotal), 2);
      v_allocated_lines := v_allocated_lines + v_line_net;
    end if;
    v_effective_unit := v_line_net / v_qty;
    if v_effective_unit < v_product.minimum_selling_price then
      raise exception 'Discount places % below its minimum selling price', v_product.name;
    end if;
    if v_product.current_stock < v_qty then raise exception 'Insufficient stock for %', v_product.name; end if;

    insert into public.sale_items(
      store_id, sale_id, product_id, product_name, unit, quantity, unit_price,
      total_price, buying_price_at_sale, gross_profit, returned_quantity
    ) values (
      v_store_id, v_sale_id, v_product.id, v_product.name, v_product.unit, v_qty,
      round(v_effective_unit, 2), v_line_net, v_product.buying_price,
      round(v_line_net - (v_product.buying_price * v_qty), 2), 0
    );

    insert into public.stock_movements(
      store_id, product_id, movement_type, quantity, previous_stock, new_stock,
      reference_id, created_by, approval_status, notes
    ) values (
      v_store_id, v_product.id, 'sale', v_qty, v_product.current_stock,
      v_product.current_stock - v_qty, v_sale_id, auth.uid(), 'not_required', 'Sale ' || v_invoice
    );
    update public.products set current_stock = current_stock - v_qty, updated_at = now() where id = v_product.id;
  end loop;

  for v_pay in select value from jsonb_array_elements(p_payments) loop
    v_method := v_pay->>'payment_method';
    v_amount := (v_pay->>'amount')::numeric;
    declare v_payment_id uuid := gen_random_uuid();
    begin
      insert into public.payments(
        id, store_id, sale_id, customer_id, seller_id, amount, payment_method, reference_no, notes
      ) values (
        v_payment_id, v_store_id, v_sale_id, p_customer_id, auth.uid(), v_amount, v_method,
        nullif(trim(coalesce(v_pay->>'reference_no','')), ''), p_notes
      );
      insert into public.cash_ledger(
        store_id, user_id, direction, payment_method, amount, source_type, source_id, description
      ) values (
        v_store_id, auth.uid(), 'inflow', v_method, v_amount, 'sale_payment', v_payment_id, 'Sale ' || v_invoice
      );
    end;
  end loop;

  perform public.log_action('create_cash_sale_v2', 'sales', v_sale_id, null,
    jsonb_build_object('invoice_no', v_invoice, 'total', v_total, 'payment_count', v_payment_count));
  perform private.complete_operation(v_guard_id, v_sale_id);
  return v_sale_id;
end;
$$;

-- Return value is allocated from the eligible line value. For a credit sale,
-- the collected portion is refunded and the outstanding portion is removed
-- from receivables in the same transaction.
create or replace function public.record_return_v2(
  p_sale_id uuid,
  p_items jsonb,
  p_refund_method text,
  p_reason text,
  p_idempotency_key text default null
) returns uuid
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_store_id uuid := public.current_user_store_id();
  v_role text := public.current_user_role();
  v_return_id uuid := gen_random_uuid();
  v_return_no text := public.new_return_no();
  v_sale public.sales%rowtype;
  v_sale_item public.sale_items%rowtype;
  v_product public.products%rowtype;
  v_item jsonb;
  v_qty numeric(14,2);
  v_eligible numeric(14,2) := 0;
  v_line_refund numeric(14,2);
  v_already_refunded numeric(14,2);
  v_remaining_qty numeric(14,2);
  v_remaining_amount numeric(14,2);
  v_cash_refund numeric(14,2);
  v_credit_adjustment numeric(14,2);
  v_claim jsonb;
  v_guard_id uuid;
begin
  if v_store_id is null then raise exception 'User profile/store not found'; end if;
  if v_role not in ('owner','manager') then raise exception 'Only owner or manager can process returns'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Return items are required'; end if;
  if p_refund_method not in ('cash','bank','mobile_money','credit_adjustment') then raise exception 'Invalid refund method'; end if;
  if p_reason is null or length(trim(p_reason)) < 3 then raise exception 'Return reason is required'; end if;

  v_claim := private.claim_operation(v_store_id, 'return', p_idempotency_key, auth.uid());
  if not (v_claim->>'claimed')::boolean then return (v_claim->>'result_id')::uuid; end if;
  v_guard_id := (v_claim->>'guard_id')::uuid;

  select * into v_sale from public.sales
  where id = p_sale_id and store_id = v_store_id and status = 'completed'
  for update;
  if not found then raise exception 'Completed sale not found'; end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    if v_qty is null or v_qty <= 0 or v_qty <> round(v_qty, 2) then raise exception 'Return quantity must be positive exact quantity'; end if;
    select * into v_sale_item from public.sale_items
    where id = (v_item->>'sale_item_id')::uuid and sale_id = p_sale_id and store_id = v_store_id
    for update;
    if not found then raise exception 'Sale item not found'; end if;
    v_remaining_qty := v_sale_item.quantity - v_sale_item.returned_quantity;
    if v_qty > v_remaining_qty then raise exception 'Return quantity exceeds remaining sold quantity for %', v_sale_item.product_name; end if;
    select coalesce(sum(ri.total_price), 0) into v_already_refunded
    from public.return_items ri join public.returns r on r.id = ri.return_id
    where ri.sale_item_id = v_sale_item.id and r.status = 'completed';
    v_remaining_amount := greatest(0, v_sale_item.total_price - v_already_refunded);
    if abs(v_qty - v_remaining_qty) <= 0.000001 then
      v_line_refund := v_remaining_amount;
    else
      v_line_refund := least(v_remaining_amount, round(v_sale_item.total_price * v_qty / v_sale_item.quantity, 2));
    end if;
    if v_line_refund <= 0 then raise exception 'No refundable amount remains for %', v_sale_item.product_name; end if;
    v_eligible := v_eligible + v_line_refund;
  end loop;

  if v_sale.sale_type = 'credit' and p_refund_method <> 'credit_adjustment' then
    v_cash_refund := least(v_eligible, v_sale.paid_amount);
    v_credit_adjustment := v_eligible - v_cash_refund;
  elsif p_refund_method = 'credit_adjustment' then
    if v_sale.sale_type <> 'credit' then raise exception 'Credit adjustment is only valid for credit sales'; end if;
    if v_eligible > v_sale.balance_amount then raise exception 'Credit adjustment exceeds the outstanding invoice balance'; end if;
    v_cash_refund := 0;
    v_credit_adjustment := v_eligible;
  else
    if v_eligible > v_sale.paid_amount then raise exception 'Cash/bank refund exceeds the amount paid'; end if;
    v_cash_refund := v_eligible;
    v_credit_adjustment := 0;
  end if;

  insert into public.returns(
    id, store_id, sale_id, customer_id, seller_id, return_no, subtotal, refund_amount,
    refund_method, reason, status, created_by, cash_refund_amount, credit_adjustment_amount
  ) values (
    v_return_id, v_store_id, p_sale_id, v_sale.customer_id, v_sale.seller_id, v_return_no,
    v_eligible, v_cash_refund, p_refund_method, trim(p_reason), 'completed', auth.uid(),
    v_cash_refund, v_credit_adjustment
  );

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    select * into v_sale_item from public.sale_items
    where id = (v_item->>'sale_item_id')::uuid and sale_id = p_sale_id and store_id = v_store_id for update;
    v_remaining_qty := v_sale_item.quantity - v_sale_item.returned_quantity;
    select coalesce(sum(ri.total_price), 0) into v_already_refunded
    from public.return_items ri join public.returns r on r.id = ri.return_id
    where ri.sale_item_id = v_sale_item.id and r.status = 'completed';
    v_remaining_amount := greatest(0, v_sale_item.total_price - v_already_refunded);
    if abs(v_qty - v_remaining_qty) <= 0.000001 then
      v_line_refund := v_remaining_amount;
    else
      v_line_refund := least(v_remaining_amount, round(v_sale_item.total_price * v_qty / v_sale_item.quantity, 2));
    end if;
    select * into v_product from public.products where id = v_sale_item.product_id and store_id = v_store_id for update;
    insert into public.return_items(
      store_id, return_id, sale_item_id, product_id, product_name, unit, quantity, unit_price, total_price
    ) values (
      v_store_id, v_return_id, v_sale_item.id, v_sale_item.product_id, v_sale_item.product_name,
      v_sale_item.unit, v_qty, round(v_line_refund / v_qty, 2), v_line_refund
    );
    update public.sale_items set returned_quantity = returned_quantity + v_qty where id = v_sale_item.id;
    insert into public.stock_movements(
      store_id, product_id, movement_type, quantity, previous_stock, new_stock,
      reference_id, created_by, approval_status, notes
    ) values (
      v_store_id, v_product.id, 'return', v_qty, v_product.current_stock, v_product.current_stock + v_qty,
      v_return_id, auth.uid(), 'not_required', 'Return ' || v_return_no
    );
    update public.products set current_stock = current_stock + v_qty, updated_at = now() where id = v_product.id;
  end loop;

  if v_cash_refund > 0 then
    insert into public.cash_ledger(
      store_id, user_id, direction, payment_method, amount, source_type, source_id, description
    ) values (
      v_store_id, auth.uid(), 'outflow', p_refund_method, v_cash_refund, 'return_refund', v_return_id, 'Return ' || v_return_no
    );
  end if;

  update public.sales
  set refunded_amount = refunded_amount + v_eligible,
      paid_amount = greatest(0, paid_amount - v_cash_refund),
      balance_amount = greatest(0, balance_amount - v_credit_adjustment),
      payment_status = case
        when greatest(0, balance_amount - v_credit_adjustment) = 0 then 'paid'
        when greatest(0, paid_amount - v_cash_refund) > 0 then 'partial'
        else 'unpaid'
      end
  where id = p_sale_id;

  if v_sale.customer_id is not null then
    update public.customers c
    set total_balance = coalesce((
      select sum(s.balance_amount) from public.sales s
      where s.store_id = c.store_id and s.customer_id = c.id and s.sale_type = 'credit' and s.status = 'completed'
    ), 0)
    where c.id = v_sale.customer_id and c.store_id = v_store_id;
  end if;

  perform public.log_action('record_return_v2', 'returns', v_return_id, null,
    jsonb_build_object('sale_id', p_sale_id, 'eligible_value', v_eligible,
      'cash_refund', v_cash_refund, 'credit_adjustment', v_credit_adjustment));
  perform private.complete_operation(v_guard_id, v_return_id);
  return v_return_id;
end;
$$;

-- Closing totals use ledger business_date, not a UTC/local cast. Submitted
-- closings can still be viewed; only an auditable reopen permits new postings.
create or replace function public.submit_daily_cash_closing_v2(
  p_closing_date date,
  p_actual_cash numeric,
  p_notes text default null
) returns uuid
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_store_id uuid := public.current_user_store_id();
  v_role text := public.current_user_role();
  v_id uuid;
  v_cash numeric(14,2) := 0;
  v_bank numeric(14,2) := 0;
  v_mobile numeric(14,2) := 0;
  v_credit numeric(14,2) := 0;
  v_existing_status text;
begin
  if v_store_id is null then raise exception 'User profile/store not found'; end if;
  if v_role not in ('owner','manager','seller') then raise exception 'Not allowed'; end if;
  if p_actual_cash is null or p_actual_cash < 0 or p_actual_cash <> round(p_actual_cash, 2) then
    raise exception 'Actual cash must be non-negative exact cents';
  end if;
  if p_closing_date is null then raise exception 'Closing date is required'; end if;

  select status into v_existing_status from public.daily_cash_closings
  where store_id = v_store_id and seller_id = auth.uid() and closing_date = p_closing_date;
  if v_existing_status = 'approved' then raise exception 'An approved closing cannot be overwritten'; end if;

  select coalesce(sum(case when direction = 'inflow' then amount else -amount end), 0)
    into v_cash from public.cash_ledger
    where store_id = v_store_id and user_id = auth.uid() and payment_method = 'cash' and business_date = p_closing_date;
  select coalesce(sum(case when direction = 'inflow' then amount else -amount end), 0)
    into v_bank from public.cash_ledger
    where store_id = v_store_id and user_id = auth.uid() and payment_method = 'bank' and business_date = p_closing_date;
  select coalesce(sum(case when direction = 'inflow' then amount else -amount end), 0)
    into v_mobile from public.cash_ledger
    where store_id = v_store_id and user_id = auth.uid() and payment_method = 'mobile_money' and business_date = p_closing_date;
  select coalesce(sum(total_amount - refunded_amount), 0)
    into v_credit from public.sales
    where store_id = v_store_id and seller_id = auth.uid() and sale_type = 'credit'
      and status = 'completed' and business_date = p_closing_date;

  insert into public.daily_cash_closings(
    store_id, seller_id, closing_date, expected_cash, actual_cash, cash_difference,
    bank_total, mobile_money_total, credit_sales_total, notes, status, submitted_at
  ) values (
    v_store_id, auth.uid(), p_closing_date, v_cash, p_actual_cash, p_actual_cash - v_cash,
    v_bank, v_mobile, v_credit, p_notes, 'submitted', now()
  )
  on conflict (store_id, seller_id, closing_date) do update set
    expected_cash = excluded.expected_cash, actual_cash = excluded.actual_cash,
    cash_difference = excluded.cash_difference, bank_total = excluded.bank_total,
    mobile_money_total = excluded.mobile_money_total, credit_sales_total = excluded.credit_sales_total,
    notes = excluded.notes, status = 'submitted', submitted_at = now(), reviewed_by = null, reviewed_at = null
  returning id into v_id;

  perform public.log_action('submit_daily_cash_closing_v2', 'daily_cash_closings', v_id, null,
    jsonb_build_object('business_date', p_closing_date, 'expected_cash', v_cash, 'actual_cash', p_actual_cash));
  return v_id;
end;
$$;

-- Keep the corrected functions available to the authenticated application.
revoke all on function private.store_business_date(uuid, timestamptz) from public, anon, authenticated;
revoke all on function private.assert_business_date_open(uuid, uuid, timestamptz) from public, anon, authenticated;
revoke all on function private.set_financial_business_date() from public, anon, authenticated;
revoke all on function private.guard_financial_posting() from public, anon, authenticated;
revoke all on function public.reopen_daily_cash_closing_v2(uuid, text) from public, anon, authenticated;
grant execute on function public.reopen_daily_cash_closing_v2(uuid, text) to authenticated;
revoke all on function public.create_cash_sale_v2(uuid, jsonb, jsonb, numeric, text, text) from public, anon, authenticated;
grant execute on function public.create_cash_sale_v2(uuid, jsonb, jsonb, numeric, text, text) to authenticated;
revoke all on function public.record_return_v2(uuid, jsonb, text, text, text) from public, anon, authenticated;
grant execute on function public.record_return_v2(uuid, jsonb, text, text, text) to authenticated;
revoke all on function public.submit_daily_cash_closing_v2(date, numeric, text) from public, anon, authenticated;
grant execute on function public.submit_daily_cash_closing_v2(date, numeric, text) to authenticated;

alter table public.daily_cash_closing_corrections enable row level security;
drop policy if exists "closing corrections owner read" on public.daily_cash_closing_corrections;
create policy "closing corrections owner read"
on public.daily_cash_closing_corrections for select to authenticated
using (store_id = (select public.current_user_store_id()) and (select public.current_user_role()) = 'owner');
revoke insert, update, delete on public.daily_cash_closing_corrections from public, anon, authenticated;
