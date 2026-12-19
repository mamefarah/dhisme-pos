-- Dhisme POS 1.3 Stage 2: owner reporting and controlled shop workflows.
-- Existing transaction history is preserved. New reports expose source counts,
-- data-quality flags, snapshot dates, and the assumptions used.

alter table public.products add column if not exists sku text;
alter table public.products add column if not exists barcode text;
create unique index if not exists idx_products_store_sku
  on public.products(store_id, lower(sku)) where sku is not null and length(trim(sku)) > 0;
create unique index if not exists idx_products_store_barcode
  on public.products(store_id, barcode) where barcode is not null and length(trim(barcode)) > 0;

alter table public.sales add column if not exists fulfillment_status text not null default 'not_required';
alter table public.sales add column if not exists delivery_address text;
alter table public.sales add column if not exists delivery_reference text;
alter table public.sales add column if not exists fulfillment_updated_at timestamptz;
alter table public.sales drop constraint if exists sales_fulfillment_status_check;
alter table public.sales add constraint sales_fulfillment_status_check
  check (fulfillment_status in ('not_required','pending','picked_up','out_for_delivery','delivered','cancelled'));

-- Purchase orders remain separate from stock receipts. A receipt can be
-- partial, and each receipt is idempotent and auditable.
create table if not exists public.purchase_orders (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  supplier_id uuid references public.suppliers(id),
  order_no text not null,
  status text not null default 'ordered'
    check (status in ('draft','ordered','partially_received','received','cancelled')),
  ordered_date date not null default current_date,
  expected_date date,
  notes text,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  unique(store_id, order_no)
);

create table if not exists public.purchase_order_items (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  purchase_order_id uuid not null references public.purchase_orders(id) on delete cascade,
  product_id uuid not null references public.products(id),
  product_name text not null,
  unit text not null,
  quantity_ordered numeric(14,2) not null check (quantity_ordered > 0),
  quantity_received numeric(14,2) not null default 0 check (quantity_received >= 0),
  unit_cost numeric(14,2) not null check (unit_cost >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.purchase_receipts (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  purchase_order_id uuid not null references public.purchase_orders(id),
  receipt_ref text,
  received_by uuid references public.profiles(id),
  received_at timestamptz not null default now(),
  notes text
);

create table if not exists public.purchase_receipt_items (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  receipt_id uuid not null references public.purchase_receipts(id) on delete cascade,
  purchase_order_item_id uuid not null references public.purchase_order_items(id),
  quantity numeric(14,2) not null check (quantity > 0),
  unit_cost numeric(14,2) not null check (unit_cost >= 0),
  total_cost numeric(14,2) not null check (total_cost >= 0)
);

create table if not exists public.stock_counts (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  count_date date not null,
  status text not null default 'completed' check (status in ('draft','completed','cancelled')),
  notes text,
  counted_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.stock_count_items (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  stock_count_id uuid not null references public.stock_counts(id) on delete cascade,
  product_id uuid not null references public.products(id),
  system_quantity numeric(14,2) not null,
  counted_quantity numeric(14,2) not null check (counted_quantity >= 0),
  difference numeric(14,2) not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_purchase_orders_store_date on public.purchase_orders(store_id, ordered_date desc);
create index if not exists idx_purchase_order_items_order on public.purchase_order_items(purchase_order_id);
create index if not exists idx_purchase_receipts_order on public.purchase_receipts(purchase_order_id, received_at desc);
create index if not exists idx_stock_counts_store_date on public.stock_counts(store_id, count_date desc);
create index if not exists idx_stock_count_items_count on public.stock_count_items(stock_count_id);

alter table public.purchase_orders enable row level security;
alter table public.purchase_order_items enable row level security;
alter table public.purchase_receipts enable row level security;
alter table public.purchase_receipt_items enable row level security;
alter table public.stock_counts enable row level security;
alter table public.stock_count_items enable row level security;

do $$
declare
  v_table text;
begin
  foreach v_table in array array[
    'purchase_orders','purchase_order_items','purchase_receipts',
    'purchase_receipt_items','stock_counts','stock_count_items'
  ] loop
    execute format('drop policy if exists %I on public.%I', v_table || ' read store', v_table);
    execute format(
      'create policy %I on public.%I for select to authenticated using (store_id = (select public.current_user_store_id()))',
      v_table || ' read store', v_table
    );
  end loop;
end $$;

-- Every stock-in operation that changes both stock and buying price becomes a
-- weighted-average cost update. Sales and returns leave the existing cost
-- unchanged because their buying price does not change.
create or replace function private.apply_weighted_average_cost()
returns trigger
language plpgsql
set search_path = public, private
as $$
declare
  v_delta numeric(14,2);
  v_old_value numeric(18,4);
begin
  if new.current_stock > old.current_stock
     and new.buying_price is distinct from old.buying_price
     and new.current_stock > 0 then
    v_delta := new.current_stock - old.current_stock;
    v_old_value := old.current_stock * old.buying_price;
    new.buying_price := round((v_old_value + v_delta * new.buying_price) / new.current_stock, 2);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_products_weighted_average_cost on public.products;
create trigger trg_products_weighted_average_cost
before update of current_stock, buying_price on public.products
for each row execute function private.apply_weighted_average_cost();

-- Credit due dates are derived from the customer terms at posting time. A
-- zero credit_days value intentionally remains an explicit unknown due date.
create or replace function private.set_financial_business_date()
returns trigger
language plpgsql
security definer
set search_path = public, private
as $$
begin
  if tg_table_name = 'sales' then
    new.business_date := private.store_business_date(new.store_id, coalesce(new.created_at, now()));
    if new.sale_type = 'credit' and new.due_date is null and new.customer_id is not null then
      select case when c.credit_days > 0 then new.business_date + c.credit_days else null end
        into new.due_date
      from public.customers c
      where c.id = new.customer_id and c.store_id = new.store_id;
    end if;
  elsif tg_table_name = 'cash_ledger' then
    new.business_date := private.store_business_date(new.store_id, coalesce(new.occurred_at, now()));
  end if;
  return new;
end;
$$;

create or replace function public.lookup_products_v2(
  p_query text,
  p_limit integer default 30
) returns jsonb
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_store_id uuid := public.current_user_store_id();
  v_role text := public.current_user_role();
  v_query text := lower(trim(coalesce(p_query, '')));
  v_result jsonb;
begin
  if v_store_id is null then raise exception 'User profile/store not found'; end if;
  if v_role not in ('owner','manager','seller') then raise exception 'Not allowed'; end if;
  if length(v_query) < 1 then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.exact_match desc, x.name), '[]'::jsonb)
  into v_result
  from (
    select p.id, p.name, p.unit, p.sku, p.barcode, p.selling_price, p.current_stock,
      case when lower(coalesce(p.sku,'')) = v_query or lower(coalesce(p.barcode,'')) = v_query then 1 else 0 end as exact_match
    from public.products p
    where p.store_id = v_store_id and p.is_active = true
      and (lower(p.name) like '%' || v_query || '%'
        or lower(coalesce(p.sku,'')) like '%' || v_query || '%'
        or lower(coalesce(p.barcode,'')) like '%' || v_query || '%')
    order by exact_match desc, p.name
    limit greatest(1, least(coalesce(p_limit, 30), 100))
  ) x;
  return v_result;
end;
$$;

create or replace function public.update_sale_fulfillment_v2(
  p_sale_id uuid,
  p_status text,
  p_address text default null,
  p_reference text default null
) returns uuid
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_store_id uuid := public.current_user_store_id();
  v_role text := public.current_user_role();
  v_id uuid;
begin
  if v_role not in ('owner','manager','seller') then raise exception 'Not allowed'; end if;
  if p_status not in ('not_required','pending','picked_up','out_for_delivery','delivered','cancelled') then raise exception 'Invalid fulfillment status'; end if;
  update public.sales s
  set fulfillment_status = p_status,
      delivery_address = coalesce(nullif(trim(p_address), ''), s.delivery_address),
      delivery_reference = coalesce(nullif(trim(p_reference), ''), s.delivery_reference),
      fulfillment_updated_at = now()
  where s.id = p_sale_id and s.store_id = v_store_id
    and (v_role in ('owner','manager') or s.seller_id = auth.uid());
  if not found then raise exception 'Sale not found or not permitted'; end if;
  select id into v_id from public.sales where id = p_sale_id;
  perform public.log_action('update_sale_fulfillment_v2', 'sales', p_sale_id, null,
    jsonb_build_object('status', p_status, 'address', p_address, 'reference', p_reference));
  return v_id;
end;
$$;

create or replace function public.create_purchase_order_v2(
  p_supplier_id uuid,
  p_items jsonb,
  p_expected_date date default null,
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
  v_id uuid := gen_random_uuid();
  v_order_no text := 'PO-' || to_char(clock_timestamp(), 'YYYYMMDDHH24MISSMS');
  v_item jsonb;
  v_product public.products%rowtype;
  v_qty numeric(14,2);
  v_cost numeric(14,2);
  v_claim jsonb;
  v_guard_id uuid;
begin
  if v_role not in ('owner','manager') then raise exception 'Only owner or manager can create purchase orders'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Purchase order items are required'; end if;
  v_claim := private.claim_operation(v_store_id, 'purchase_order', p_idempotency_key, auth.uid());
  if not (v_claim->>'claimed')::boolean then return (v_claim->>'result_id')::uuid; end if;
  v_guard_id := (v_claim->>'guard_id')::uuid;

  insert into public.purchase_orders(id, store_id, supplier_id, order_no, expected_date, notes, created_by)
  values (v_id, v_store_id, p_supplier_id, v_order_no, p_expected_date, p_notes, auth.uid());
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    v_cost := (v_item->>'unit_cost')::numeric;
    if v_qty is null or v_qty <= 0 or v_qty <> round(v_qty, 2) or v_cost is null or v_cost < 0 or v_cost <> round(v_cost, 2) then
      raise exception 'Purchase order quantities and costs must use exact supported precision';
    end if;
    select * into v_product from public.products where id = (v_item->>'product_id')::uuid and store_id = v_store_id and is_active = true;
    if not found then raise exception 'Product not found'; end if;
    insert into public.purchase_order_items(
      store_id, purchase_order_id, product_id, product_name, unit, quantity_ordered, unit_cost
    ) values (v_store_id, v_id, v_product.id, v_product.name, v_product.unit, v_qty, v_cost);
  end loop;
  perform public.log_action('create_purchase_order_v2', 'purchase_orders', v_id, null,
    jsonb_build_object('order_no', v_order_no, 'item_count', jsonb_array_length(p_items)));
  perform private.complete_operation(v_guard_id, v_id);
  return v_id;
end;
$$;

create or replace function public.receive_purchase_order_v2(
  p_purchase_order_id uuid,
  p_items jsonb,
  p_receipt_ref text default null,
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
  v_receipt_id uuid := gen_random_uuid();
  v_order public.purchase_orders%rowtype;
  v_order_item public.purchase_order_items%rowtype;
  v_product public.products%rowtype;
  v_item jsonb;
  v_qty numeric(14,2);
  v_cost numeric(14,2);
  v_claim jsonb;
  v_guard_id uuid;
begin
  if v_role not in ('owner','manager') then raise exception 'Only owner or manager can receive purchase orders'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Receipt items are required'; end if;
  v_claim := private.claim_operation(v_store_id, 'purchase_receipt', p_idempotency_key, auth.uid());
  if not (v_claim->>'claimed')::boolean then return (v_claim->>'result_id')::uuid; end if;
  v_guard_id := (v_claim->>'guard_id')::uuid;
  select * into v_order from public.purchase_orders where id = p_purchase_order_id and store_id = v_store_id for update;
  if not found or v_order.status = 'cancelled' then raise exception 'Purchase order not found or cancelled'; end if;

  insert into public.purchase_receipts(id, store_id, purchase_order_id, receipt_ref, received_by, notes)
  values (v_receipt_id, v_store_id, p_purchase_order_id, nullif(trim(coalesce(p_receipt_ref, '')), ''), auth.uid(), p_notes);
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_qty := (v_item->>'quantity')::numeric;
    v_cost := (v_item->>'unit_cost')::numeric;
    if v_qty is null or v_qty <= 0 or v_qty <> round(v_qty, 2) or v_cost is null or v_cost < 0 or v_cost <> round(v_cost, 2) then
      raise exception 'Receipt quantities and costs must use exact supported precision';
    end if;
    select * into v_order_item from public.purchase_order_items
    where id = (v_item->>'order_item_id')::uuid and purchase_order_id = p_purchase_order_id for update;
    if not found then raise exception 'Purchase order item not found'; end if;
    if v_order_item.quantity_received + v_qty > v_order_item.quantity_ordered then raise exception 'Receipt exceeds ordered quantity'; end if;
    select * into v_product from public.products where id = v_order_item.product_id and store_id = v_store_id for update;
    insert into public.purchase_receipt_items(
      store_id, receipt_id, purchase_order_item_id, quantity, unit_cost, total_cost
    ) values (v_store_id, v_receipt_id, v_order_item.id, v_qty, v_cost, round(v_qty * v_cost, 2));
    insert into public.stock_movements(
      store_id, product_id, movement_type, quantity, previous_stock, new_stock,
      reference_id, created_by, approval_status, notes
    ) values (
      v_store_id, v_product.id, 'purchase', v_qty, v_product.current_stock,
      v_product.current_stock + v_qty, v_receipt_id, auth.uid(), 'not_required', 'Purchase order receipt'
    );
    update public.products
    set current_stock = current_stock + v_qty, buying_price = v_cost, updated_at = now()
    where id = v_product.id;
    update public.purchase_order_items set quantity_received = quantity_received + v_qty where id = v_order_item.id;
  end loop;

  update public.purchase_orders o
  set status = case
    when exists (select 1 from public.purchase_order_items i where i.purchase_order_id = o.id and i.quantity_received < i.quantity_ordered) then 'partially_received'
    else 'received'
  end
  where o.id = p_purchase_order_id;
  perform public.log_action('receive_purchase_order_v2', 'purchase_receipts', v_receipt_id, null,
    jsonb_build_object('purchase_order_id', p_purchase_order_id));
  perform private.complete_operation(v_guard_id, v_receipt_id);
  return v_receipt_id;
end;
$$;

create or replace function public.submit_stock_count_v2(
  p_count_date date,
  p_items jsonb,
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
  v_count_id uuid := gen_random_uuid();
  v_product public.products%rowtype;
  v_item jsonb;
  v_counted numeric(14,2);
  v_difference numeric(14,2);
  v_claim jsonb;
  v_guard_id uuid;
begin
  if v_role not in ('owner','manager') then raise exception 'Only owner or manager can submit stock counts'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Stock count items are required'; end if;
  v_claim := private.claim_operation(v_store_id, 'stock_count', p_idempotency_key, auth.uid());
  if not (v_claim->>'claimed')::boolean then return (v_claim->>'result_id')::uuid; end if;
  v_guard_id := (v_claim->>'guard_id')::uuid;
  insert into public.stock_counts(id, store_id, count_date, notes, counted_by)
  values (v_count_id, v_store_id, coalesce(p_count_date, private.store_business_date(v_store_id)), p_notes, auth.uid());
  for v_item in select value from jsonb_array_elements(p_items) loop
    v_counted := (v_item->>'counted_quantity')::numeric;
    if v_counted is null or v_counted < 0 or v_counted <> round(v_counted, 2) then raise exception 'Counted quantity is invalid'; end if;
    select * into v_product from public.products where id = (v_item->>'product_id')::uuid and store_id = v_store_id for update;
    if not found then raise exception 'Product not found'; end if;
    v_difference := v_counted - v_product.current_stock;
    insert into public.stock_count_items(store_id, stock_count_id, product_id, system_quantity, counted_quantity, difference)
    values (v_store_id, v_count_id, v_product.id, v_product.current_stock, v_counted, v_difference);
    if v_difference <> 0 then
      insert into public.stock_movements(
        store_id, product_id, movement_type, quantity, previous_stock, new_stock,
        reference_id, created_by, approval_status, notes
      ) values (
        v_store_id, v_product.id,
        case when v_difference > 0 then 'adjustment_in' else 'adjustment_out' end,
        abs(v_difference), v_product.current_stock, v_counted, v_count_id, auth.uid(), 'not_required', 'Physical stock count'
      );
      update public.products set current_stock = v_counted, updated_at = now() where id = v_product.id;
    end if;
  end loop;
  perform public.log_action('submit_stock_count_v2', 'stock_counts', v_count_id, null,
    jsonb_build_object('count_date', p_count_date, 'item_count', jsonb_array_length(p_items)));
  perform private.complete_operation(v_guard_id, v_count_id);
  return v_count_id;
end;
$$;

create or replace function public.owner_dashboard_v2(
  p_snapshot_at timestamptz default now()
) returns jsonb
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_store_id uuid := public.current_user_store_id();
  v_role text := public.current_user_role();
  v_snapshot_date date;
  v_week_start date;
  v_daily_gross numeric(14,2) := 0;
  v_weekly_gross numeric(14,2) := 0;
  v_daily_returns numeric(14,2) := 0;
  v_weekly_returns numeric(14,2) := 0;
  v_daily_cash numeric(14,2) := 0;
  v_weekly_cash numeric(14,2) := 0;
  v_daily_cogs numeric(14,2) := 0;
  v_weekly_cogs numeric(14,2) := 0;
  v_inventory numeric(14,2) := 0;
  v_payables numeric(14,2) := 0;
  v_overdue numeric(14,2) := 0;
  v_unknown_due integer := 0;
  v_unknown_cost integer := 0;
  v_unmatched integer := 0;
  v_trace jsonb;
  v_trend jsonb;
begin
  if v_store_id is null then raise exception 'User profile/store not found'; end if;
  if v_role not in ('owner','manager') then raise exception 'Owner reports require owner or manager role'; end if;
  v_snapshot_date := private.store_business_date(v_store_id, coalesce(p_snapshot_at, now()));
  v_week_start := v_snapshot_date - 6;

  select coalesce(sum(s.total_amount),0) into v_daily_gross from public.sales s
    where s.store_id=v_store_id and s.status='completed' and s.business_date=v_snapshot_date;
  select coalesce(sum(s.total_amount),0) into v_weekly_gross from public.sales s
    where s.store_id=v_store_id and s.status='completed' and s.business_date between v_week_start and v_snapshot_date;
  select coalesce(sum(r.subtotal),0) into v_daily_returns from public.returns r
    where r.store_id=v_store_id and r.status='completed'
      and private.store_business_date(v_store_id, r.created_at)=v_snapshot_date;
  select coalesce(sum(r.subtotal),0) into v_weekly_returns from public.returns r
    where r.store_id=v_store_id and r.status='completed'
      and private.store_business_date(v_store_id, r.created_at) between v_week_start and v_snapshot_date;
  select coalesce(sum(case when cl.direction='inflow' then cl.amount else -cl.amount end),0)
    into v_daily_cash from public.cash_ledger cl
    where cl.store_id=v_store_id and cl.business_date=v_snapshot_date
      and cl.source_type in ('sale_payment','customer_payment','return_refund');
  select coalesce(sum(case when cl.direction='inflow' then cl.amount else -cl.amount end),0)
    into v_weekly_cash from public.cash_ledger cl
    where cl.store_id=v_store_id and cl.business_date between v_week_start and v_snapshot_date
      and cl.source_type in ('sale_payment','customer_payment','return_refund');
  select coalesce(sum((si.quantity-si.returned_quantity)*coalesce(si.buying_price_at_sale,0)),0)
    into v_daily_cogs from public.sale_items si join public.sales s on s.id=si.sale_id
    where s.store_id=v_store_id and s.status='completed' and s.business_date=v_snapshot_date;
  select coalesce(sum((si.quantity-si.returned_quantity)*coalesce(si.buying_price_at_sale,0)),0)
    into v_weekly_cogs from public.sale_items si join public.sales s on s.id=si.sale_id
    where s.store_id=v_store_id and s.status='completed' and s.business_date between v_week_start and v_snapshot_date;
  select coalesce(sum(p.current_stock*p.buying_price),0), count(*) filter (where p.current_stock > 0 and p.buying_price <= 0)
    into v_inventory, v_unknown_cost from public.products p where p.store_id=v_store_id and p.is_active=true;
  select coalesce(sum(p.balance_amount),0) into v_payables from public.purchases p
    where p.store_id=v_store_id and p.balance_amount > 0;
  select coalesce(sum(s.balance_amount),0) into v_overdue from public.sales s
    where s.store_id=v_store_id and s.status='completed' and s.sale_type='credit' and s.balance_amount>0
      and s.due_date is not null and s.due_date < v_snapshot_date;
  select count(*) into v_unknown_due from public.sales s
    where s.store_id=v_store_id and s.status='completed' and s.sale_type='credit' and s.balance_amount>0 and s.due_date is null;
  select count(*) into v_unmatched from public.cash_ledger cl
    where cl.store_id=v_store_id and cl.payment_method in ('bank','mobile_money')
      and cl.source_type in ('sale_payment','customer_payment')
      and not exists (
        select 1 from public.payments p where p.id=cl.source_id and nullif(trim(p.reference_no),'') is not null
        union all
        select 1 from public.customer_payments cp where cp.id=cl.source_id and nullif(trim(cp.reference_no),'') is not null
      );

  select coalesce(jsonb_agg(jsonb_build_object(
    'business_date', d.day,
    'net_sales', coalesce(s.gross,0)-coalesce(r.refunds,0),
    'cash_collected', coalesce(c.cash,0),
    'gross_profit', coalesce(s.gross,0)-coalesce(r.refunds,0)-coalesce(cost.cogs,0)
  ) order by d.day), '[]'::jsonb)
  into v_trend
  from generate_series(v_week_start, v_snapshot_date, interval '1 day') as d(day)
  left join lateral (
    select sum(s.total_amount) as gross from public.sales s
    where s.store_id=v_store_id and s.status='completed' and s.business_date=d.day
  ) s on true
  left join lateral (
    select sum(r.subtotal) as refunds from public.returns r
    where r.store_id=v_store_id and r.status='completed' and private.store_business_date(v_store_id,r.created_at)=d.day
  ) r on true
  left join lateral (
    select sum(case when cl.direction='inflow' then cl.amount else -cl.amount end) as cash from public.cash_ledger cl
    where cl.store_id=v_store_id and cl.business_date=d.day and cl.source_type in ('sale_payment','customer_payment','return_refund')
  ) c on true
  left join lateral (
    select sum((si.quantity-si.returned_quantity)*coalesce(si.buying_price_at_sale,0)) as cogs
    from public.sale_items si join public.sales s2 on s2.id=si.sale_id
    where s2.store_id=v_store_id and s2.status='completed' and s2.business_date=d.day
  ) cost on true;

  select jsonb_build_object(
    'invoices', (select count(*) from public.sales s where s.store_id=v_store_id and s.status='completed' and s.business_date between v_week_start and v_snapshot_date),
    'payments', (select count(*) from public.payments p where p.store_id=v_store_id and private.store_business_date(v_store_id,p.created_at) between v_week_start and v_snapshot_date),
    'returns', (select count(*) from public.returns r where r.store_id=v_store_id and r.status='completed' and private.store_business_date(v_store_id,r.created_at) between v_week_start and v_snapshot_date),
    'stock_movements', (select count(*) from public.stock_movements sm where sm.store_id=v_store_id and private.store_business_date(v_store_id,sm.created_at) between v_week_start and v_snapshot_date),
    'till_records', (select count(*) from public.daily_cash_closings c where c.store_id=v_store_id and c.closing_date between v_week_start and v_snapshot_date)
  ) into v_trace;

  return jsonb_build_object(
    'snapshot_date', v_snapshot_date,
    'daily', jsonb_build_object(
      'net_sales', v_daily_gross-v_daily_returns,
      'cash_collected', v_daily_cash,
      'gross_profit', v_daily_gross-v_daily_returns-v_daily_cogs
    ),
    'weekly', jsonb_build_object(
      'net_sales', v_weekly_gross-v_weekly_returns,
      'cash_collected', v_weekly_cash,
      'gross_profit', v_weekly_gross-v_weekly_returns-v_weekly_cogs
    ),
    'inventory_value', v_inventory,
    'supplier_payables', v_payables,
    'overdue_receivables', v_overdue,
    'weekly_sales_profit_trend', v_trend,
    'quality_flags', jsonb_build_object(
      'incomplete_cost_data', v_unknown_cost,
      'unknown_due_dates', v_unknown_due,
      'unmatched_bank_or_mobile_payments', v_unmatched
    ),
    'trace', v_trace,
    'assumptions', jsonb_build_array(
      'Net sales use posted completed invoice totals less returns posted in the snapshot period.',
      'Cash collected is the signed cash ledger for sale and customer-payment inflows, including refunds.',
      'Gross profit uses buying_price_at_sale snapshots and flags unknown current inventory costs.',
      'Receivables are overdue only when a credit invoice has an explicit due date before the snapshot date.',
      'Inventory value uses current stock multiplied by weighted-average buying price.'
    )
  );
end;
$$;

revoke all on function private.apply_weighted_average_cost() from public, anon, authenticated;
do $$
declare r record;
begin
  for r in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in (
      'lookup_products_v2','update_sale_fulfillment_v2','create_purchase_order_v2',
      'receive_purchase_order_v2','submit_stock_count_v2','owner_dashboard_v2'
    )
  loop
    execute format('revoke all on function %s from public, anon, authenticated', r.signature);
    execute format('grant execute on function %s to authenticated', r.signature);
  end loop;
end $$;
