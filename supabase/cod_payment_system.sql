-- =============================================================================
-- Sheetal Delivery COD Payment Management System (UPI QR + Cash + Settlements)
-- Shared Supabase PostgreSQL Schema, Constraints, Indexes, RLS, Triggers & RPCs
--
-- Project: kmiuxdaaznmzdbhmrmmh
-- Safe to re-run (idempotent DDL). Does NOT alter existing online Razorpay flow.
-- =============================================================================

begin;

create schema if not exists private;

-- Ensure admin helper matches existing Sheetal admin schema
create or replace function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'admin'
  );
$$;

revoke all on function private.is_admin() from public;
grant execute on function private.is_admin() to anon, authenticated, service_role;

-- Ensure driver helper exists
create or replace function public.is_sheetal_driver()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.drivers d where d.id = auth.uid()
  );
$$;

revoke all on function public.is_sheetal_driver() from public;
grant execute on function public.is_sheetal_driver() to authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 1) Minimal additive columns on public.orders (keeps existing online columns)
-- -----------------------------------------------------------------------------
alter table public.orders
  add column if not exists cod_payment_method text;

alter table public.orders
  add column if not exists cod_collected_at timestamptz;

alter table public.orders
  add column if not exists cod_collected_by uuid references public.drivers (id) on delete set null;

do $$
begin
  alter table public.orders
    add constraint orders_cod_payment_method_check
    check (cod_payment_method is null or cod_payment_method in ('upi_qr', 'cash'));
exception when duplicate_object then null;
end $$;

create index if not exists orders_cod_method_status_idx
  on public.orders (payment_method, payment_status, cod_payment_method);

create index if not exists orders_cod_collected_by_idx
  on public.orders (cod_collected_by, cod_collected_at desc)
  where cod_collected_by is not null;

-- Allow admins to read all delivery partners for COD outstanding & settlement views
drop policy if exists "Admins read drivers" on public.drivers;
create policy "Admins read drivers"
  on public.drivers
  for select
  to authenticated
  using (private.is_admin());

-- -----------------------------------------------------------------------------
-- 2) Razorpay Dynamic QR attempts for COD orders
-- -----------------------------------------------------------------------------
create table if not exists public.cod_payment_qrs (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders (id) on delete cascade,
  driver_id uuid not null references public.drivers (id) on delete restrict,
  razorpay_qr_id text not null unique,
  image_url text not null,
  amount_paise bigint not null check (amount_paise > 0),
  currency text not null default 'INR' check (currency = 'INR'),
  status text not null default 'active'
    check (status in ('active', 'paid', 'expired', 'closed', 'failed')),
  close_reason text,
  expires_at timestamptz not null,
  closed_at timestamptz,
  razorpay_payment_id text,
  failure_reason text,
  raw_response jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Prevent duplicate active QR generation for the same order
create unique index if not exists cod_payment_qrs_one_active_per_order
  on public.cod_payment_qrs (order_id)
  where status = 'active';

create index if not exists cod_payment_qrs_order_created_idx
  on public.cod_payment_qrs (order_id, created_at desc);

create index if not exists cod_payment_qrs_driver_created_idx
  on public.cod_payment_qrs (driver_id, created_at desc);

-- -----------------------------------------------------------------------------
-- 3) Webhook & payment verification event log (idempotency + audit)
-- -----------------------------------------------------------------------------
create table if not exists public.payment_webhook_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null default 'razorpay' check (provider in ('razorpay')),
  event_id text unique,
  event_type text not null,
  razorpay_qr_id text,
  razorpay_payment_id text,
  order_id uuid references public.orders (id) on delete set null,
  amount_paise bigint,
  currency text,
  signature_verified boolean not null default false,
  processing_status text not null default 'received'
    check (processing_status in ('received', 'processed', 'ignored', 'duplicate', 'rejected', 'error')),
  error_message text,
  payload jsonb not null default '{}'::jsonb,
  received_at timestamptz not null default now(),
  processed_at timestamptz
);

create unique index if not exists payment_webhook_events_payment_event_uniq
  on public.payment_webhook_events (provider, razorpay_payment_id, event_type)
  where razorpay_payment_id is not null and processing_status = 'processed';

create index if not exists payment_webhook_events_order_idx
  on public.payment_webhook_events (order_id, received_at desc);

create index if not exists payment_webhook_events_qr_idx
  on public.payment_webhook_events (razorpay_qr_id, received_at desc);

-- -----------------------------------------------------------------------------
-- 4) Verified COD collections (exactly one verified collection per order)
-- -----------------------------------------------------------------------------
create table if not exists public.cod_collections (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null unique references public.orders (id) on delete cascade,
  driver_id uuid not null references public.drivers (id) on delete restrict,
  collection_method text not null check (collection_method in ('upi_qr', 'cash')),
  amount_paise bigint not null check (amount_paise > 0),
  status text not null default 'verified' check (status in ('verified', 'voided')),
  verification_source text not null
    check (verification_source in ('razorpay_webhook', 'razorpay_api_reconcile', 'driver_cash_confirmation')),
  qr_record_id uuid references public.cod_payment_qrs (id) on delete set null,
  razorpay_qr_id text,
  razorpay_payment_id text unique,
  webhook_event_id uuid references public.payment_webhook_events (id) on delete set null,
  idempotency_key text unique,
  notes text,
  collected_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create index if not exists cod_collections_driver_collected_idx
  on public.cod_collections (driver_id, collected_at desc);

create index if not exists cod_collections_method_collected_idx
  on public.cod_collections (collection_method, collected_at desc);

-- -----------------------------------------------------------------------------
-- 5) Cash settlement requests & settlement history
-- -----------------------------------------------------------------------------
create table if not exists public.cash_settlement_requests (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null references public.drivers (id) on delete restrict,
  amount_paise bigint not null check (amount_paise > 0),
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected', 'cancelled')),
  handover_mode text not null default 'store_cash'
    check (handover_mode in ('store_cash', 'bank_deposit', 'upi_transfer')),
  reference_note text,
  driver_note text,
  idempotency_key text not null unique,
  reviewed_by uuid references auth.users (id) on delete set null,
  reviewed_at timestamptz,
  admin_note text,
  rejection_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint cash_settlement_review_consistency check (
    (status = 'pending' and reviewed_at is null)
    or (status in ('approved', 'rejected', 'cancelled') and reviewed_at is not null)
  )
);

create index if not exists cash_settlement_requests_driver_created_idx
  on public.cash_settlement_requests (driver_id, created_at desc);

create index if not exists cash_settlement_requests_status_created_idx
  on public.cash_settlement_requests (status, created_at desc);

-- -----------------------------------------------------------------------------
-- 6) Partner COD wallet balances (maintained atomically inside DB RPCs)
-- -----------------------------------------------------------------------------
create table if not exists public.driver_cod_balances (
  driver_id uuid primary key references public.drivers (id) on delete cascade,
  total_cash_collected_paise bigint not null default 0 check (total_cash_collected_paise >= 0),
  total_upi_qr_collected_paise bigint not null default 0 check (total_upi_qr_collected_paise >= 0),
  total_settled_paise bigint not null default 0 check (total_settled_paise >= 0),
  pending_settlement_paise bigint not null default 0 check (pending_settlement_paise >= 0),
  cash_outstanding_paise bigint not null default 0 check (cash_outstanding_paise >= 0),
  updated_at timestamptz not null default now(),
  constraint driver_cod_balances_equation check (
    cash_outstanding_paise = total_cash_collected_paise - total_settled_paise
  ),
  constraint driver_cod_balances_pending_cap check (
    pending_settlement_paise <= cash_outstanding_paise
  )
);

-- -----------------------------------------------------------------------------
-- 7) Immutable append-only financial audit ledger
-- -----------------------------------------------------------------------------
create table if not exists public.driver_financial_ledger (
  id uuid primary key default gen_random_uuid(),
  driver_id uuid not null references public.drivers (id) on delete restrict,
  entry_type text not null check (
    entry_type in (
      'cod_cash_collected',
      'cod_upi_qr_collected',
      'cash_settlement_approved',
      'cash_settlement_rejected_memo'
    )
  ),
  order_id uuid references public.orders (id) on delete set null,
  collection_id uuid references public.cod_collections (id) on delete set null,
  settlement_id uuid references public.cash_settlement_requests (id) on delete set null,
  amount_paise bigint not null check (amount_paise >= 0),
  cash_delta_paise bigint not null,
  balance_after_paise bigint not null check (balance_after_paise >= 0),
  description text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

create unique index if not exists driver_ledger_collection_uniq
  on public.driver_financial_ledger (entry_type, collection_id)
  where collection_id is not null;

create unique index if not exists driver_ledger_settlement_uniq
  on public.driver_financial_ledger (entry_type, settlement_id)
  where settlement_id is not null;

create index if not exists driver_ledger_driver_created_idx
  on public.driver_financial_ledger (driver_id, created_at desc);

create or replace function public.guard_ledger_immutable()
returns trigger
language plpgsql
as $$
begin
  raise exception 'Financial ledger entries are immutable and cannot be modified or deleted.'
    using errcode = '42501';
end;
$$;

drop trigger if exists driver_financial_ledger_immutable on public.driver_financial_ledger;
create trigger driver_financial_ledger_immutable
  before update or delete on public.driver_financial_ledger
  for each row execute function public.guard_ledger_immutable();

-- -----------------------------------------------------------------------------
-- 8) Orders integrity trigger: prevent unpaid COD delivery & unauthorized edits
-- -----------------------------------------------------------------------------
create or replace function public.guard_orders_cod_integrity()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_internal boolean := current_setting('app.cod_internal', true) = '1';
  v_role text := coalesce(auth.role(), '');
  v_is_service boolean := v_internal or v_role = 'service_role' or auth.uid() is null;
  v_is_admin boolean := false;
  v_is_cancel_unpaid boolean :=
    lower(coalesce(new.status, '')) = 'cancelled'
    and lower(coalesce(old.status, '')) in ('awaiting_payment', 'placed', 'preparing')
    and lower(coalesce(old.payment_status, '')) is distinct from 'paid'
    and lower(coalesce(new.payment_status, '')) in ('pending', 'failed');
begin
  if not v_is_service then
    v_is_admin := private.is_admin();

    -- Only Edge Functions / service_role RPCs may mutate payment or COD collection fields
    -- (except unpaid pre-pickup cancellation transitions via cancel_customer_order).
    if not v_is_admin and (
      (new.payment_status is distinct from old.payment_status and not v_is_cancel_unpaid)
      or new.payment_method is distinct from old.payment_method
      or new.cod_payment_method is distinct from old.cod_payment_method
      or new.cod_collected_at is distinct from old.cod_collected_at
      or new.cod_collected_by is distinct from old.cod_collected_by
      or new.razorpay_order_id is distinct from old.razorpay_order_id
      or new.razorpay_payment_id is distinct from old.razorpay_payment_id
      or new.razorpay_signature is distinct from old.razorpay_signature
      or new.total is distinct from old.total
    ) then
      raise exception 'Payment and COD collection fields can only be updated by verified server workflows.'
        using errcode = '42501';
    end if;
  end if;

  -- Block marking any COD order as delivered until payment is verified in cod_collections.
  if lower(coalesce(new.status, '')) = 'delivered'
     and lower(coalesce(old.status, '')) is distinct from 'delivered'
     and lower(coalesce(new.payment_method, 'cod')) = 'cod' then
    if lower(coalesce(new.payment_status, '')) is distinct from 'paid'
       or not exists (
         select 1
         from public.cod_collections cc
         where cc.order_id = new.id
           and cc.status = 'verified'
       ) then
      raise exception 'COD payment must be collected and verified before marking this order delivered.'
        using errcode = 'P0001';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists orders_guard_cod_integrity on public.orders;
create trigger orders_guard_cod_integrity
  before update on public.orders
  for each row execute function public.guard_orders_cod_integrity();

create or replace function public.close_qrs_on_order_cancel()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if lower(coalesce(new.status, '')) = 'cancelled'
     and lower(coalesce(old.status, '')) is distinct from 'cancelled' then
    update public.cod_payment_qrs
    set status = 'closed',
        closed_at = coalesce(closed_at, now()),
        close_reason = coalesce(close_reason, 'order_cancelled'),
        updated_at = now()
    where order_id = new.id
      and status = 'active';
  end if;
  return new;
end;
$$;

drop trigger if exists orders_close_qrs_on_cancel on public.orders;
create trigger orders_close_qrs_on_cancel
  after update of status on public.orders
  for each row execute function public.close_qrs_on_order_cancel();

-- -----------------------------------------------------------------------------
-- 9) Row Level Security (Strict Read-only for clients; Writes via Edge Functions)
-- -----------------------------------------------------------------------------
alter table public.cod_payment_qrs enable row level security;
alter table public.payment_webhook_events enable row level security;
alter table public.cod_collections enable row level security;
alter table public.cash_settlement_requests enable row level security;
alter table public.driver_cod_balances enable row level security;
alter table public.driver_financial_ledger enable row level security;

-- Revoke direct write permissions from authenticated/anon users
revoke insert, update, delete on public.cod_payment_qrs from anon, authenticated;
revoke insert, update, delete on public.payment_webhook_events from anon, authenticated;
revoke insert, update, delete on public.cod_collections from anon, authenticated;
revoke insert, update, delete on public.cash_settlement_requests from anon, authenticated;
revoke insert, update, delete on public.driver_cod_balances from anon, authenticated;
revoke insert, update, delete on public.driver_financial_ledger from anon, authenticated;

grant select on public.cod_payment_qrs to authenticated;
grant select on public.payment_webhook_events to authenticated;
grant select on public.cod_collections to authenticated;
grant select on public.cash_settlement_requests to authenticated;
grant select on public.driver_cod_balances to authenticated;
grant select on public.driver_financial_ledger to authenticated;

drop policy if exists "Drivers and admins read cod_payment_qrs" on public.cod_payment_qrs;
create policy "Drivers and admins read cod_payment_qrs"
  on public.cod_payment_qrs
  for select to authenticated
  using (driver_id = auth.uid() or private.is_admin());

drop policy if exists "Admins read payment_webhook_events" on public.payment_webhook_events;
create policy "Admins read payment_webhook_events"
  on public.payment_webhook_events
  for select to authenticated
  using (private.is_admin());

drop policy if exists "Drivers customers admins read cod_collections" on public.cod_collections;
create policy "Drivers customers admins read cod_collections"
  on public.cod_collections
  for select to authenticated
  using (
    driver_id = auth.uid()
    or private.is_admin()
    or exists (
      select 1 from public.orders o
      where o.id = order_id
        and o.user_id::text = auth.uid()::text
    )
  );

drop policy if exists "Drivers and admins read cash_settlement_requests" on public.cash_settlement_requests;
create policy "Drivers and admins read cash_settlement_requests"
  on public.cash_settlement_requests
  for select to authenticated
  using (driver_id = auth.uid() or private.is_admin());

drop policy if exists "Drivers and admins read driver_cod_balances" on public.driver_cod_balances;
create policy "Drivers and admins read driver_cod_balances"
  on public.driver_cod_balances
  for select to authenticated
  using (driver_id = auth.uid() or private.is_admin());

drop policy if exists "Drivers and admins read driver_financial_ledger" on public.driver_financial_ledger;
create policy "Drivers and admins read driver_financial_ledger"
  on public.driver_financial_ledger
  for select to authenticated
  using (driver_id = auth.uid() or private.is_admin());

-- -----------------------------------------------------------------------------
-- 10) Transactional PostgreSQL RPCs (executed ONLY by service_role Edge Functions)
-- -----------------------------------------------------------------------------

-- 10a) Complete verified COD UPI QR payment atomically (idempotent)
create or replace function public.complete_cod_qr_payment(
  p_order_id uuid,
  p_qr_record_id uuid,
  p_razorpay_qr_id text,
  p_razorpay_payment_id text,
  p_amount_paise bigint,
  p_verification_source text,
  p_webhook_event_id uuid default null,
  p_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_qr public.cod_payment_qrs%rowtype;
  v_existing public.cod_collections%rowtype;
  v_expected_paise bigint;
  v_driver_id uuid;
  v_collection public.cod_collections%rowtype;
  v_balance public.driver_cod_balances%rowtype;
begin
  perform set_config('app.cod_internal', '1', true);

  if p_razorpay_payment_id is null or trim(p_razorpay_payment_id) = '' then
    raise exception 'p_razorpay_payment_id is required' using errcode = '22023';
  end if;

  -- Lock order row to eliminate webhook/poll race conditions
  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Order not found');
  end if;

  -- Lock QR record if supplied
  if p_qr_record_id is not null then
    select * into v_qr from public.cod_payment_qrs where id = p_qr_record_id for update;
  elsif p_razorpay_qr_id is not null then
    select * into v_qr from public.cod_payment_qrs where razorpay_qr_id = p_razorpay_qr_id for update;
  end if;

  -- Check if already collected
  select * into v_existing
  from public.cod_collections
  where order_id = p_order_id
  for update;

  if found then
    if v_existing.razorpay_payment_id = p_razorpay_payment_id then
      return jsonb_build_object(
        'ok', true,
        'already_processed', true,
        'collection_id', v_existing.id,
        'order_id', p_order_id
      );
    end if;
    return jsonb_build_object(
      'ok', false,
      'conflict', true,
      'error', 'Order already collected via ' || v_existing.collection_method
    );
  end if;

  if lower(coalesce(v_order.payment_method, '')) is distinct from 'cod' then
    return jsonb_build_object('ok', false, 'error', 'Order is not a COD order');
  end if;

  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return jsonb_build_object(
      'ok', false,
      'cancelled_order', true,
      'error', 'Order was cancelled before payment verification'
    );
  end if;

  v_expected_paise := round(v_order.total * 100)::bigint;
  if p_amount_paise is distinct from v_expected_paise then
    return jsonb_build_object(
      'ok', false,
      'amount_mismatch', true,
      'expected_paise', v_expected_paise,
      'received_paise', p_amount_paise,
      'error', 'Payment amount mismatch'
    );
  end if;

  v_driver_id := coalesce(v_qr.driver_id, v_order.driver_id);
  if v_driver_id is null then
    return jsonb_build_object('ok', false, 'error', 'Order has no assigned driver');
  end if;

  -- Update QR record(s)
  if v_qr.id is not null then
    update public.cod_payment_qrs
    set status = 'paid',
        razorpay_payment_id = p_razorpay_payment_id,
        closed_at = coalesce(closed_at, now()),
        close_reason = coalesce(close_reason, 'paid'),
        updated_at = now()
    where id = v_qr.id;
  end if;

  update public.cod_payment_qrs
  set status = 'closed',
      closed_at = now(),
      close_reason = 'superseded_by_payment',
      updated_at = now()
  where order_id = p_order_id
    and status = 'active'
    and (v_qr.id is null or id <> v_qr.id);

  insert into public.cod_collections (
    order_id,
    driver_id,
    collection_method,
    amount_paise,
    status,
    verification_source,
    qr_record_id,
    razorpay_qr_id,
    razorpay_payment_id,
    webhook_event_id,
    idempotency_key,
    notes
  ) values (
    p_order_id,
    v_driver_id,
    'upi_qr',
    v_expected_paise,
    'verified',
    p_verification_source,
    v_qr.id,
    coalesce(p_razorpay_qr_id, v_qr.razorpay_qr_id),
    p_razorpay_payment_id,
    p_webhook_event_id,
    'qr:' || p_razorpay_payment_id,
    p_notes
  )
  returning * into v_collection;

  update public.orders
  set payment_status = 'paid',
      cod_payment_method = 'upi_qr',
      razorpay_payment_id = p_razorpay_payment_id,
      cod_collected_at = v_collection.collected_at,
      cod_collected_by = v_driver_id,
      updated_at = now()
  where id = p_order_id;

  -- UPI QR settles directly to merchant; cash_outstanding_paise does NOT increase.
  insert into public.driver_cod_balances (
    driver_id,
    total_upi_qr_collected_paise,
    updated_at
  ) values (
    v_driver_id,
    v_expected_paise,
    now()
  )
  on conflict (driver_id) do update
  set total_upi_qr_collected_paise = driver_cod_balances.total_upi_qr_collected_paise + excluded.total_upi_qr_collected_paise,
      updated_at = now()
  returning * into v_balance;

  insert into public.driver_financial_ledger (
    driver_id,
    entry_type,
    order_id,
    collection_id,
    amount_paise,
    cash_delta_paise,
    balance_after_paise,
    description,
    metadata
  ) values (
    v_driver_id,
    'cod_upi_qr_collected',
    p_order_id,
    v_collection.id,
    v_expected_paise,
    0,
    v_balance.cash_outstanding_paise,
    'UPI QR verified for Order #' || v_order.order_number || ' (direct to merchant)',
    jsonb_build_object(
      'razorpay_qr_id', coalesce(p_razorpay_qr_id, v_qr.razorpay_qr_id),
      'razorpay_payment_id', p_razorpay_payment_id,
      'verification_source', p_verification_source
    )
  )
  on conflict do nothing;

  return jsonb_build_object(
    'ok', true,
    'already_processed', false,
    'collection_id', v_collection.id,
    'order_id', p_order_id,
    'amount_paise', v_expected_paise,
    'razorpay_payment_id', p_razorpay_payment_id
  );
end;
$$;

-- 10b) Record physical COD cash collection atomically (never trusts client amount)
create or replace function public.record_cod_cash_collection(
  p_order_id uuid,
  p_driver_id uuid,
  p_idempotency_key text,
  p_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.orders%rowtype;
  v_existing public.cod_collections%rowtype;
  v_expected_paise bigint;
  v_collection public.cod_collections%rowtype;
  v_balance public.driver_cod_balances%rowtype;
begin
  perform set_config('app.cod_internal', '1', true);

  if p_idempotency_key is null or trim(p_idempotency_key) = '' then
    return jsonb_build_object('ok', false, 'error', 'idempotency_key required');
  end if;

  select * into v_existing
  from public.cod_collections
  where idempotency_key = p_idempotency_key;

  if found then
    return jsonb_build_object(
      'ok', true,
      'already_processed', true,
      'collection_id', v_existing.id,
      'order_id', v_existing.order_id,
      'amount_paise', v_existing.amount_paise
    );
  end if;

  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Order not found');
  end if;

  if v_order.driver_id is distinct from p_driver_id then
    return jsonb_build_object('ok', false, 'error', 'Order is not assigned to you');
  end if;

  if lower(coalesce(v_order.payment_method, '')) is distinct from 'cod' then
    return jsonb_build_object('ok', false, 'error', 'Order is not Cash on Delivery');
  end if;

  if lower(coalesce(v_order.status, '')) = 'cancelled' then
    return jsonb_build_object('ok', false, 'error', 'Order is cancelled');
  end if;

  if lower(coalesce(v_order.status, '')) is distinct from 'out_for_delivery' then
    return jsonb_build_object('ok', false, 'error', 'Pick up the order before collecting COD payment');
  end if;

  select * into v_existing
  from public.cod_collections
  where order_id = p_order_id
  for update;

  if found then
    return jsonb_build_object(
      'ok', false,
      'conflict', true,
      'collection_method', v_existing.collection_method,
      'error', 'Payment already collected via ' || v_existing.collection_method
    );
  end if;

  v_expected_paise := round(v_order.total * 100)::bigint;
  if v_expected_paise <= 0 then
    return jsonb_build_object('ok', false, 'error', 'Invalid order amount');
  end if;

  -- Close any pending active QR records for this order
  update public.cod_payment_qrs
  set status = 'closed',
      closed_at = now(),
      close_reason = 'paid_by_cash',
      updated_at = now()
  where order_id = p_order_id
    and status = 'active';

  insert into public.cod_collections (
    order_id,
    driver_id,
    collection_method,
    amount_paise,
    status,
    verification_source,
    idempotency_key,
    notes
  ) values (
    p_order_id,
    p_driver_id,
    'cash',
    v_expected_paise,
    'verified',
    'driver_cash_confirmation',
    p_idempotency_key,
    nullif(trim(coalesce(p_notes, '')), '')
  )
  returning * into v_collection;

  update public.orders
  set payment_status = 'paid',
      cod_payment_method = 'cash',
      cod_collected_at = v_collection.collected_at,
      cod_collected_by = p_driver_id,
      updated_at = now()
  where id = p_order_id;

  insert into public.driver_cod_balances (
    driver_id,
    total_cash_collected_paise,
    cash_outstanding_paise,
    updated_at
  ) values (
    p_driver_id,
    v_expected_paise,
    v_expected_paise,
    now()
  )
  on conflict (driver_id) do update
  set total_cash_collected_paise = driver_cod_balances.total_cash_collected_paise + excluded.total_cash_collected_paise,
      cash_outstanding_paise = driver_cod_balances.cash_outstanding_paise + excluded.cash_outstanding_paise,
      updated_at = now()
  returning * into v_balance;

  insert into public.driver_financial_ledger (
    driver_id,
    entry_type,
    order_id,
    collection_id,
    amount_paise,
    cash_delta_paise,
    balance_after_paise,
    description,
    metadata,
    created_by
  ) values (
    p_driver_id,
    'cod_cash_collected',
    p_order_id,
    v_collection.id,
    v_expected_paise,
    v_expected_paise,
    v_balance.cash_outstanding_paise,
    'Physical cash collected for Order #' || v_order.order_number,
    jsonb_build_object('notes', p_notes),
    p_driver_id
  );

  return jsonb_build_object(
    'ok', true,
    'already_processed', false,
    'collection_id', v_collection.id,
    'order_id', p_order_id,
    'amount_paise', v_expected_paise,
    'cash_outstanding_paise', v_balance.cash_outstanding_paise
  );
end;
$$;

-- 10c) Submit cash settlement request atomically
create or replace function public.submit_cash_settlement_request(
  p_driver_id uuid,
  p_amount_paise bigint,
  p_handover_mode text,
  p_reference_note text,
  p_driver_note text,
  p_idempotency_key text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_existing public.cash_settlement_requests%rowtype;
  v_balance public.driver_cod_balances%rowtype;
  v_available_paise bigint;
  v_req public.cash_settlement_requests%rowtype;
begin
  if p_idempotency_key is null or trim(p_idempotency_key) = '' then
    return jsonb_build_object('ok', false, 'error', 'idempotency_key required');
  end if;

  select * into v_existing
  from public.cash_settlement_requests
  where idempotency_key = p_idempotency_key;

  if found then
    return jsonb_build_object(
      'ok', true,
      'already_processed', true,
      'settlement', to_jsonb(v_existing)
    );
  end if;

  if p_amount_paise is null or p_amount_paise <= 0 then
    return jsonb_build_object('ok', false, 'error', 'Settlement amount must be greater than zero');
  end if;

  if p_handover_mode not in ('store_cash', 'bank_deposit', 'upi_transfer') then
    return jsonb_build_object('ok', false, 'error', 'Invalid handover mode');
  end if;

  insert into public.driver_cod_balances (driver_id)
  values (p_driver_id)
  on conflict (driver_id) do nothing;

  select * into v_balance
  from public.driver_cod_balances
  where driver_id = p_driver_id
  for update;

  v_available_paise := v_balance.cash_outstanding_paise - v_balance.pending_settlement_paise;
  if p_amount_paise > v_available_paise then
    return jsonb_build_object(
      'ok', false,
      'available_paise', v_available_paise,
      'error', 'Requested amount exceeds available unsubmitted COD cash (₹' || round(v_available_paise / 100.0, 2) || ')'
    );
  end if;

  insert into public.cash_settlement_requests (
    driver_id,
    amount_paise,
    status,
    handover_mode,
    reference_note,
    driver_note,
    idempotency_key
  ) values (
    p_driver_id,
    p_amount_paise,
    'pending',
    p_handover_mode,
    nullif(trim(coalesce(p_reference_note, '')), ''),
    nullif(trim(coalesce(p_driver_note, '')), ''),
    p_idempotency_key
  )
  returning * into v_req;

  update public.driver_cod_balances
  set pending_settlement_paise = pending_settlement_paise + p_amount_paise,
      updated_at = now()
  where driver_id = p_driver_id;

  return jsonb_build_object(
    'ok', true,
    'already_processed', false,
    'settlement', to_jsonb(v_req)
  );
end;
$$;

-- 10d) Admin approves or rejects a partner cash settlement atomically
create or replace function public.review_cash_settlement_request(
  p_settlement_id uuid,
  p_admin_id uuid,
  p_decision text,
  p_admin_note text default null,
  p_rejection_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_admin boolean;
  v_req public.cash_settlement_requests%rowtype;
  v_balance public.driver_cod_balances%rowtype;
begin
  select exists (
    select 1 from public.profiles p
    where p.id = p_admin_id and p.role = 'admin'
  ) into v_is_admin;

  if not v_is_admin then
    return jsonb_build_object('ok', false, 'error', 'Admin authorization required');
  end if;

  if p_decision not in ('approved', 'rejected') then
    return jsonb_build_object('ok', false, 'error', 'Decision must be approved or rejected');
  end if;

  select * into v_req
  from public.cash_settlement_requests
  where id = p_settlement_id
  for update;

  if not found then
    return jsonb_build_object('ok', false, 'error', 'Settlement request not found');
  end if;

  if v_req.status <> 'pending' then
    return jsonb_build_object(
      'ok', true,
      'already_processed', true,
      'settlement', to_jsonb(v_req)
    );
  end if;

  select * into v_balance
  from public.driver_cod_balances
  where driver_id = v_req.driver_id
  for update;

  if p_decision = 'approved' then
    if v_balance.cash_outstanding_paise < v_req.amount_paise then
      return jsonb_build_object('ok', false, 'error', 'Insufficient outstanding COD balance for settlement');
    end if;

    update public.cash_settlement_requests
    set status = 'approved',
        reviewed_by = p_admin_id,
        reviewed_at = now(),
        admin_note = nullif(trim(coalesce(p_admin_note, '')), ''),
        updated_at = now()
    where id = p_settlement_id
    returning * into v_req;

    update public.driver_cod_balances
    set total_settled_paise = total_settled_paise + v_req.amount_paise,
        pending_settlement_paise = greatest(0, pending_settlement_paise - v_req.amount_paise),
        cash_outstanding_paise = cash_outstanding_paise - v_req.amount_paise,
        updated_at = now()
    where driver_id = v_req.driver_id
    returning * into v_balance;

    insert into public.driver_financial_ledger (
      driver_id,
      entry_type,
      settlement_id,
      amount_paise,
      cash_delta_paise,
      balance_after_paise,
      description,
      metadata,
      created_by
    ) values (
      v_req.driver_id,
      'cash_settlement_approved',
      v_req.id,
      v_req.amount_paise,
      -v_req.amount_paise,
      v_balance.cash_outstanding_paise,
      'Cash settlement verified & approved by admin',
      jsonb_build_object(
        'handover_mode', v_req.handover_mode,
        'reference_note', v_req.reference_note,
        'admin_note', p_admin_note
      ),
      p_admin_id
    );
  else
    if trim(coalesce(p_rejection_reason, '')) = '' then
      return jsonb_build_object('ok', false, 'error', 'Rejection reason is required');
    end if;

    update public.cash_settlement_requests
    set status = 'rejected',
        reviewed_by = p_admin_id,
        reviewed_at = now(),
        admin_note = nullif(trim(coalesce(p_admin_note, '')), ''),
        rejection_reason = trim(p_rejection_reason),
        updated_at = now()
    where id = p_settlement_id
    returning * into v_req;

    update public.driver_cod_balances
    set pending_settlement_paise = greatest(0, pending_settlement_paise - v_req.amount_paise),
        updated_at = now()
    where driver_id = v_req.driver_id
    returning * into v_balance;

    insert into public.driver_financial_ledger (
      driver_id,
      entry_type,
      settlement_id,
      amount_paise,
      cash_delta_paise,
      balance_after_paise,
      description,
      metadata,
      created_by
    ) values (
      v_req.driver_id,
      'cash_settlement_rejected_memo',
      v_req.id,
      v_req.amount_paise,
      0,
      v_balance.cash_outstanding_paise,
      'Cash settlement request rejected: ' || trim(p_rejection_reason),
      jsonb_build_object('admin_note', p_admin_note),
      p_admin_id
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'already_processed', false,
    'settlement', to_jsonb(v_req),
    'balance', to_jsonb(v_balance)
  );
end;
$$;

-- Restrict mutating RPC execution strictly to Edge Functions (service_role)
revoke all on function public.complete_cod_qr_payment(uuid, uuid, text, text, bigint, text, uuid, text) from public, anon, authenticated;
grant execute on function public.complete_cod_qr_payment(uuid, uuid, text, text, bigint, text, uuid, text) to service_role;

revoke all on function public.record_cod_cash_collection(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.record_cod_cash_collection(uuid, uuid, text, text) to service_role;

revoke all on function public.submit_cash_settlement_request(uuid, bigint, text, text, text, text) from public, anon, authenticated;
grant execute on function public.submit_cash_settlement_request(uuid, bigint, text, text, text, text) to service_role;

revoke all on function public.review_cash_settlement_request(uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.review_cash_settlement_request(uuid, uuid, text, text, text) to service_role;

-- -----------------------------------------------------------------------------
-- 11) Enable Realtime for QR status, collections, balances & settlements
-- -----------------------------------------------------------------------------
do $$
begin
  begin
    alter publication supabase_realtime add table public.cod_payment_qrs;
  exception when others then null;
  end;
  begin
    alter publication supabase_realtime add table public.cod_collections;
  exception when others then null;
  end;
  begin
    alter publication supabase_realtime add table public.cash_settlement_requests;
  exception when others then null;
  end;
  begin
    alter publication supabase_realtime add table public.driver_cod_balances;
  exception when others then null;
  end;
end $$;

commit;

notify pgrst, 'reload schema';
