-- 042: Reject a reused operation key when the request has changed.
--
-- private.claim_operation keys a guard row only on (store, type, key). A retry
-- with the same key but a different cart, payment split, refund or user used to
-- return the original result silently, so the caller believed its new request
-- had been saved. This migration binds the normalised request (plus the caller)
-- to the guard row and rejects any later call whose request differs.
--
-- Scope: the POS checkout and return RPCs (cash_sale, credit_sale_request,
-- return). Their tested bodies are moved unchanged to private.*_core and a
-- same-signature public wrapper is placed in front, so existing app builds keep
-- working. NOTE: a later migration that recreates one of these public functions
-- with a full body would remove this guard; change the *_core function instead.
--
-- Existing guard rows (created before this migration) have no bound request and
-- keep their previous replay behaviour, so an in-flight retry from an installed
-- app is never refused because of this upgrade.
--
-- Concurrency: the core claims the guard row first. A concurrent call with the
-- same key waits on that row; once the first transaction commits (with its
-- request bound), the waiter re-reads the bound request and is rejected if it
-- differs, or receives the original result if it matches.
--
-- No new table, so no new RLS policy. operation_idempotency keeps RLS enabled
-- with all privileges revoked from public/anon/authenticated (migration 021).

alter table public.operation_idempotency
  add column if not exists request_payload jsonb;

comment on column public.operation_idempotency.request_payload is
  'Normalised request bound to this operation key. NULL for rows created before migration 042.';

create or replace function private.operation_exists(
  p_store_id uuid,
  p_operation_type text,
  p_idempotency_key text
) returns boolean
language sql
stable
security definer
set search_path = public, private
as $$
  select exists (
    select 1 from public.operation_idempotency
    where store_id = p_store_id
      and operation_type = p_operation_type
      and idempotency_key = trim(p_idempotency_key)
  )
$$;

create or replace function private.bind_operation_request(
  p_store_id uuid,
  p_operation_type text,
  p_idempotency_key text,
  p_preexisting boolean,
  p_payload jsonb
) returns void
language plpgsql
security definer
set search_path = public, private
as $$
declare
  v_bound jsonb;
begin
  if not p_preexisting then
    update public.operation_idempotency
    set request_payload = p_payload
    where store_id = p_store_id
      and operation_type = p_operation_type
      and idempotency_key = trim(p_idempotency_key)
      and request_payload is null;
  end if;

  select request_payload into v_bound
  from public.operation_idempotency
  where store_id = p_store_id
    and operation_type = p_operation_type
    and idempotency_key = trim(p_idempotency_key);

  if v_bound is not null and v_bound is distinct from p_payload then
    raise exception 'This retry does not match the original request for this operation key.'
      using errcode = 'P0001',
            hint = 'The original request was already saved. Check its record before starting a new one.';
  end if;
end;
$$;

revoke all on function private.operation_exists(uuid, text, text) from public, anon, authenticated;
revoke all on function private.bind_operation_request(uuid, text, text, boolean, jsonb) from public, anon, authenticated;

create or replace function private.normalized_lines(p_lines jsonb, p_id_field text)
returns jsonb
language sql
immutable
set search_path = public, private
as $$
  select coalesce(jsonb_agg(
           jsonb_build_object(p_id_field, e->>p_id_field, 'quantity', (e->>'quantity')::numeric)
           order by o), '[]'::jsonb)
  from jsonb_array_elements(coalesce(p_lines, '[]'::jsonb)) with ordinality as t(e, o)
$$;

create or replace function private.normalized_payments(p_payments jsonb)
returns jsonb
language sql
immutable
set search_path = public, private
as $$
  select coalesce(jsonb_agg(
           jsonb_build_object(
             'payment_method', e->>'payment_method',
             'amount', round((e->>'amount')::numeric, 2),
             'reference_no', nullif(trim(e->>'reference_no'), ''))
           order by o), '[]'::jsonb)
  from jsonb_array_elements(coalesce(p_payments, '[]'::jsonb)) with ordinality as t(e, o)
$$;

revoke all on function private.normalized_lines(jsonb, text) from public, anon, authenticated;
revoke all on function private.normalized_payments(jsonb) from public, anon, authenticated;

-- Move the tested bodies behind the guard. Privileges travel with a function, so
-- they are revoked again after the move.
alter function public.create_cash_sale_v2(uuid, jsonb, jsonb, numeric, text, text) set schema private;
alter function private.create_cash_sale_v2(uuid, jsonb, jsonb, numeric, text, text) rename to create_cash_sale_v2_core;
revoke all on function private.create_cash_sale_v2_core(uuid, jsonb, jsonb, numeric, text, text) from public, anon, authenticated;

alter function public.request_credit_sale_v2(uuid, jsonb, text, numeric, text, text) set schema private;
alter function private.request_credit_sale_v2(uuid, jsonb, text, numeric, text, text) rename to request_credit_sale_v2_core;
revoke all on function private.request_credit_sale_v2_core(uuid, jsonb, text, numeric, text, text) from public, anon, authenticated;

alter function public.record_return_v2(uuid, jsonb, text, text, text) set schema private;
alter function private.record_return_v2(uuid, jsonb, text, text, text) rename to record_return_v2_core;
revoke all on function private.record_return_v2_core(uuid, jsonb, text, text, text) from public, anon, authenticated;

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
  v_preexisting boolean := private.operation_exists(v_store_id, 'cash_sale', p_idempotency_key);
  v_result uuid;
begin
  v_result := private.create_cash_sale_v2_core(
    p_customer_id, p_items, p_payments, p_discount, p_notes, p_idempotency_key);
  perform private.bind_operation_request(
    v_store_id, 'cash_sale', p_idempotency_key, v_preexisting,
    jsonb_build_object(
      'user_id', auth.uid(),
      'customer_id', p_customer_id,
      'items', private.normalized_lines(p_items, 'product_id'),
      'payments', private.normalized_payments(p_payments),
      'discount', round(coalesce(p_discount, 0), 2),
      'notes', p_notes));
  return v_result;
end;
$$;

create or replace function public.request_credit_sale_v2(
  p_customer_id uuid,
  p_items jsonb,
  p_reason text,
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
  v_preexisting boolean := private.operation_exists(v_store_id, 'credit_sale_request', p_idempotency_key);
  v_result uuid;
begin
  v_result := private.request_credit_sale_v2_core(
    p_customer_id, p_items, p_reason, p_discount, p_notes, p_idempotency_key);
  perform private.bind_operation_request(
    v_store_id, 'credit_sale_request', p_idempotency_key, v_preexisting,
    jsonb_build_object(
      'user_id', auth.uid(),
      'customer_id', p_customer_id,
      'items', private.normalized_lines(p_items, 'product_id'),
      'reason', p_reason,
      'discount', round(coalesce(p_discount, 0), 2),
      'notes', p_notes));
  return v_result;
end;
$$;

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
  v_preexisting boolean := private.operation_exists(v_store_id, 'return', p_idempotency_key);
  v_result uuid;
begin
  v_result := private.record_return_v2_core(
    p_sale_id, p_items, p_refund_method, p_reason, p_idempotency_key);
  perform private.bind_operation_request(
    v_store_id, 'return', p_idempotency_key, v_preexisting,
    jsonb_build_object(
      'user_id', auth.uid(),
      'sale_id', p_sale_id,
      'items', private.normalized_lines(p_items, 'sale_item_id'),
      'refund_method', p_refund_method,
      'reason', p_reason));
  return v_result;
end;
$$;

revoke all on function public.create_cash_sale_v2(uuid, jsonb, jsonb, numeric, text, text) from public, anon, authenticated;
grant execute on function public.create_cash_sale_v2(uuid, jsonb, jsonb, numeric, text, text) to authenticated;
revoke all on function public.request_credit_sale_v2(uuid, jsonb, text, numeric, text, text) from public, anon, authenticated;
grant execute on function public.request_credit_sale_v2(uuid, jsonb, text, numeric, text, text) to authenticated;
revoke all on function public.record_return_v2(uuid, jsonb, text, text, text) from public, anon, authenticated;
grant execute on function public.record_return_v2(uuid, jsonb, text, text, text) to authenticated;
