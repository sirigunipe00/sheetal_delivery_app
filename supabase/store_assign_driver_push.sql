-- When a store manually assigns a delivery partner, push FCM to that rider.
-- Deploy edge function first:
--   supabase functions deploy notify-assigned-driver --no-verify-jwt
-- Optional DB settings (defaults match existing notify-* functions):
--   alter database postgres set app.settings.notify_assigned_driver_url =
--     'https://kmiuxdaaznmzdbhmrmmh.supabase.co/functions/v1/notify-assigned-driver';
--   alter database postgres set app.settings.notify_drivers_key = '<SERVICE_ROLE_KEY>';

create extension if not exists pg_net;

create or replace function public.request_assigned_driver_push(
  p_order_id uuid,
  p_driver_id uuid
)
returns void
language plpgsql
security definer
set search_path = public, net, extensions
as $$
declare
  edge_url text := coalesce(
    nullif(current_setting('app.settings.notify_assigned_driver_url', true), ''),
    'https://kmiuxdaaznmzdbhmrmmh.supabase.co/functions/v1/notify-assigned-driver'
  );
  edge_key text := coalesce(
    nullif(current_setting('app.settings.notify_assigned_driver_key', true), ''),
    nullif(current_setting('app.settings.notify_drivers_key', true), '')
  );
  v_headers jsonb := jsonb_build_object('Content-Type', 'application/json');
begin
  if p_order_id is null or p_driver_id is null then
    return;
  end if;

  if edge_key is not null then
    v_headers := v_headers || jsonb_build_object('Authorization', 'Bearer ' || edge_key);
  end if;

  perform net.http_post(
    url := edge_url,
    headers := v_headers,
    body := jsonb_build_object(
      'order_id', p_order_id,
      'driver_id', p_driver_id
    )
  );
exception
  when undefined_function then
    raise notice 'pg_net missing — deploy notify-assigned-driver and enable pg_net';
  when others then
    raise notice 'Assigned-driver push request failed: %', sqlerrm;
end;
$$;

revoke all on function public.request_assigned_driver_push(uuid, uuid) from public;
grant execute on function public.request_assigned_driver_push(uuid, uuid) to service_role;
grant execute on function public.request_assigned_driver_push(uuid, uuid) to authenticated;

-- Store manual assign: set driver, expire other alerts, notify the assigned rider.
create or replace function public.store_assign_order_driver(
  p_order_id uuid,
  p_driver_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_wh uuid := public.caller_store_warehouse_id();
  v_order public.orders%rowtype;
  v_driver public.drivers%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Please log in.' using errcode = '28000';
  end if;

  select * into v_order from public.orders where id = p_order_id for update;
  if not found then
    raise exception 'Order not found.' using errcode = 'P0002';
  end if;

  if not (public.is_sheetal_admin() or (v_wh is not null and v_order.warehouse_id = v_wh)) then
    raise exception 'Not authorized for this order.' using errcode = '42501';
  end if;

  if lower(coalesce(v_order.store_status, '')) <> 'accepted' then
    raise exception 'Accept the order first.' using errcode = 'P0001';
  end if;

  if lower(coalesce(v_order.status, '')) in ('out_for_delivery', 'delivered', 'cancelled') then
    raise exception 'Cannot change rider once order is %.', v_order.status using errcode = 'P0001';
  end if;

  if v_order.driver_id is not null and v_order.driver_id is distinct from p_driver_id then
    raise exception 'A rider is already assigned to this order.' using errcode = 'P0001';
  end if;

  select * into v_driver from public.drivers where id = p_driver_id;
  if not found or lower(coalesce(v_driver.verification_status, '')) <> 'approved' then
    raise exception 'Selected rider is not approved.' using errcode = 'P0001';
  end if;

  if coalesce(v_driver.is_online, false) is not true then
    raise exception 'Selected rider is offline. Assign an online partner.' using errcode = 'P0001';
  end if;

  update public.orders
  set driver_id = p_driver_id,
      status = case when lower(status) = 'placed' then 'preparing' else status end,
      updated_at = now()
  where id = p_order_id
  returning * into v_order;

  -- Expire every other pending offer; mark / insert assigned rider as accepted.
  update public.driver_order_alerts
  set status = 'expired',
      responded_at = coalesce(responded_at, now())
  where order_id = p_order_id
    and status = 'pending'
    and driver_id is distinct from p_driver_id;

  insert into public.driver_order_alerts (driver_id, order_id, status, responded_at)
  values (p_driver_id, p_order_id, 'accepted', now())
  on conflict (driver_id, order_id) do update
    set status = 'accepted',
        responded_at = coalesce(public.driver_order_alerts.responded_at, now());

  -- Push only the assigned rider (not the nearby broadcast).
  perform public.request_assigned_driver_push(p_order_id, p_driver_id);

  return jsonb_build_object('ok', true, 'order_id', v_order.id, 'driver_id', v_order.driver_id);
end;
$$;

revoke all on function public.store_assign_order_driver(uuid, uuid) from public;
grant execute on function public.store_assign_order_driver(uuid, uuid) to authenticated;
