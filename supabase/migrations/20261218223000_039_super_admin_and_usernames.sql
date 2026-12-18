-- Super-admin role, optional usernames, global cross-store read access for
-- super_admin, profiles privilege-escalation hardening, and a service_role-only
-- session revocation helper for the admin-reset-password Edge Function.
--
-- Notes:
--   * Do NOT create super_admin users via public signup. Provision the initial
--     super_admin with the Supabase Admin API / CLI using SUPABASE_SERVICE_ROLE_KEY,
--     email '<username>@local.dhisme.pos', email_confirm = true, and a matching
--     public.profiles row (role = 'super_admin', username = '<username>').
--   * Existing owner/manager/seller RLS policies on financial/POS tables remain
--     intentionally unchanged; super_admin routes to its own admin screen.
--
-- How to run:
--   Supabase CLI:       supabase db push
--   Supabase Dashboard: SQL Editor -> paste this file -> Run

-- ─── 1. Extend profiles.role check constraint to include super_admin ──────────
alter table public.profiles
  drop constraint if exists profiles_role_check;

alter table public.profiles
  add constraint profiles_role_check
  check (role in ('owner', 'manager', 'seller', 'super_admin'));

-- ─── 2. Optional unique username column on profiles ───────────────────────────
alter table public.profiles
  add column if not exists username text;

alter table public.profiles
  drop constraint if exists profiles_username_check;

alter table public.profiles
  add constraint profiles_username_check
  check (username is null or username ~ '^[a-z0-9][a-z0-9._-]{2,31}$');

create unique index if not exists idx_profiles_username_unique
  on public.profiles (lower(username))
  where username is not null;

-- ─── 3. Tighten profiles UPDATE RLS (close role-escalation gap) ───────────────
-- Previous policy had no WITH CHECK clause and no exclusion for super_admin,
-- so an owner sharing a store_id could have escalated to super_admin or altered
-- a super_admin row.
drop policy if exists "owner updates profiles" on public.profiles;

create policy "owner updates profiles"
on public.profiles
for update
to authenticated
using (
  store_id = (select public.current_user_store_id())
  and (select public.current_user_role()) = 'owner'
  and role <> 'super_admin'
)
with check (
  store_id = (select public.current_user_store_id())
  and (select public.current_user_role()) = 'owner'
  and role in ('owner', 'manager', 'seller')
);

-- ─── 4. Defense-in-depth trigger preventing client privilege escalation ───────
create or replace function public.protect_profile_role_and_store()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if current_user in ('authenticated', 'anon') then
    if new.store_id is distinct from old.store_id then
      raise exception 'Cannot change profile store_id';
    end if;
    if old.role = 'super_admin' then
      raise exception 'Cannot modify super_admin profile via client update';
    end if;
    if new.role = 'super_admin' then
      raise exception 'Cannot assign super_admin role via client update';
    end if;
    if new.username is distinct from old.username then
      raise exception 'Cannot change profile username via client update';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_protect_profile_role_and_store on public.profiles;

create trigger trg_protect_profile_role_and_store
  before update on public.profiles
  for each row
  execute function public.protect_profile_role_and_store();

-- ─── 5. Global cross-store SELECT policies for super_admin ────────────────────
drop policy if exists "super_admin reads all profiles" on public.profiles;

create policy "super_admin reads all profiles"
on public.profiles
for select
to authenticated
using (
  (select public.current_user_role()) = 'super_admin'
);

drop policy if exists "super_admin reads all stores" on public.stores;

create policy "super_admin reads all stores"
on public.stores
for select
to authenticated
using (
  (select public.current_user_role()) = 'super_admin'
);

-- ─── 6. service_role-only session revocation helper ───────────────────────────
-- Used by the admin-reset-password Edge Function after auth.admin.updateUserById
-- so existing refresh tokens/sessions for the target user are invalidated.
create or replace function public.revoke_user_sessions(p_user_id uuid)
returns integer
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  v_deleted integer := 0;
begin
  if p_user_id is null then
    raise exception 'p_user_id is required';
  end if;

  if to_regclass('auth.refresh_tokens') is not null then
    delete from auth.refresh_tokens
    where user_id = p_user_id::text;
  end if;

  if to_regclass('auth.sessions') is not null then
    delete from auth.sessions
    where user_id = p_user_id;
    get diagnostics v_deleted = row_count;
  end if;

  return v_deleted;
end;
$$;

revoke all on function public.revoke_user_sessions(uuid) from public, anon, authenticated;
grant execute on function public.revoke_user_sessions(uuid) to service_role;
