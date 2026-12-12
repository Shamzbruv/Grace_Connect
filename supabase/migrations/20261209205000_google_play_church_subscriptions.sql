alter table public.church_subscriptions
  drop constraint church_subscriptions_no_automatic_billing_check,
  add constraint church_subscriptions_no_automatic_billing_check check (
    source = 'web_checkout' or (source = 'google_play' and provider = 'google_play')
    or (not auto_renews and not auto_converts and next_charge_at is null)
  );

create table private.google_play_church_purchases (
  token_hash text primary key check (token_hash ~ '^[a-f0-9]{64}$'),
  checkout_id uuid not null unique references public.church_checkout_sessions(id) on delete cascade,
  observed_at timestamptz not null,
  successful_order_id text
);
alter table private.google_play_church_purchases enable row level security;
revoke all on private.google_play_church_purchases from public, anon, authenticated;

-- The church has one billing record. Serialize checkout creation and settlement
-- with the same lock already used for successful Fygaro webhooks.
create function private.guard_church_checkout_provider()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_sub public.church_subscriptions;
  v_other text;
begin
  if new.provider not in ('google_play', 'fygaro') then return new; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('web_billing:' || new.church_id, 0));
  select s.* into v_sub from public.church_subscriptions s
  join public.churches c on (s.church_id = c.id or s.church_id = c."placeId")
  where c.id = new.church_id limit 1;

  if v_sub.provider = 'google_play' and (
    v_sub.auto_renews or v_sub.provider_status in ('SUBSCRIPTION_STATE_ON_HOLD', 'SUBSCRIPTION_STATE_PAUSED')
    or (v_sub.status in ('active', 'trialing', 'grace_period') and v_sub.current_period_end > now())
  ) then
    raise exception 'This church already has a subscription managed by Google Play' using errcode = '23514';
  end if;
  if new.provider = 'google_play' and v_sub.status in ('active', 'trialing', 'grace_period')
    and greatest(v_sub.current_period_end, v_sub.free_until, v_sub.grace_until) > now() then
    raise exception 'This church already has an active subscription' using errcode = '23514';
  end if;

  v_other := case new.provider when 'google_play' then 'fygaro' else 'google_play' end;
  if exists (
    select 1 from public.church_checkout_sessions s
    where s.church_id = new.church_id and s.provider = v_other and s.status = 'created'
      and s.created_at > now() - (case v_other when 'fygaro' then interval '1 day' else interval '15 minutes' end)
  ) then
    raise exception 'This church already started checkout with another provider' using errcode = '23514';
  end if;
  if new.provider = 'google_play' and exists (
    select 1 from public.church_checkout_sessions s
    where s.church_id = new.church_id and s.provider = 'google_play' and s.status = 'created'
      and s.created_at > now() - interval '15 minutes' and s.requested_by is distinct from new.requested_by
  ) then
    raise exception 'Another church leader already started Google Play checkout' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger guard_church_checkout_provider
before insert on public.church_checkout_sessions
for each row execute function private.guard_church_checkout_provider();

create function public.start_google_play_checkout_internal(
  p_actor_id uuid, p_church_id text, p_tier_code text, p_account_id text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_church_id text;
  v_context jsonb;
  v_session jsonb;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required' using errcode = '42501';
  end if;
  v_context := public.get_web_subscription_portal_context_internal(p_actor_id);
  v_church_id := v_context->>'churchId';
  if v_church_id is distinct from p_church_id or p_account_id !~ '^[a-f0-9]{64}$'
    or v_context#>>'{calculatedTier,tierCode}' is distinct from p_tier_code then
    raise exception 'The church or monthly plan changed. Refresh and try again.' using errcode = '22023';
  end if;

  v_session := public.start_web_checkout_session_internal(
    p_actor_id, p_tier_code, 'USD', 'google_play', null
  );
  update public.church_checkout_sessions s set provider_customer_id = p_account_id
    where s.id = (v_session->>'sessionId')::uuid;
  return v_session;
end;
$$;

create function public.apply_google_play_subscription_internal(
  p_checkout_id uuid, p_account_id text, p_actor_id uuid,
  p_token_hash text, p_linked_token_hash text, p_product_id text, p_google_state text,
  p_access_state text, p_auto_renews boolean, p_start timestamptz, p_end timestamptz,
  p_successful_order_id text, p_observed_at timestamptz, p_test_church_id text default null
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_purchase private.google_play_church_purchases;
  v_session public.church_checkout_sessions;
  v_sub public.church_subscriptions;
  v_church_id text;
  v_status text;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'Service role required' using errcode = '42501';
  end if;

  select * into v_purchase from private.google_play_church_purchases
    where token_hash in (p_token_hash, p_linked_token_hash)
    order by (token_hash = p_token_hash) desc limit 1;
  select * into v_session from public.church_checkout_sessions
    where id = coalesce(v_purchase.checkout_id, p_checkout_id) and provider = 'google_play';
  if not found or (p_actor_id is not null and p_actor_id is distinct from v_session.requested_by)
    or (v_purchase.token_hash is null and (p_account_id is null
      or p_account_id is distinct from v_session.provider_customer_id))
    or (p_account_id is not null and p_account_id is distinct from v_session.provider_customer_id)
    or p_product_id is distinct from 'grace_connect_' || v_session.tier_code then
    return jsonb_build_object('accepted', false);
  end if;

  select c.id into v_church_id from public.churches c
    where c.id = v_session.church_id and c.church_status = 'approved';
  if v_church_id is null or (p_test_church_id is not null and p_test_church_id <> v_church_id) then
    return jsonb_build_object('accepted', false);
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('web_billing:' || v_church_id, 0));
  select * into v_purchase from private.google_play_church_purchases
    where checkout_id = v_session.id for update;
  if found and v_purchase.token_hash <> p_token_hash then
    -- A replacement may take over its own prior checkout, never another church's.
    if v_purchase.token_hash is distinct from p_linked_token_hash
       or p_access_state not in ('active', 'grace_period') then
      return jsonb_build_object('accepted', false);
    end if;
  end if;
  if v_purchase.observed_at >= p_observed_at then
    return jsonb_build_object('accepted', true, 'state', 'unchanged');
  end if;
  if p_access_state = 'pending' or (v_purchase.token_hash is null and p_access_state not in ('active','grace_period')) then
    return jsonb_build_object('accepted', true, 'state', p_access_state);
  end if;

  select s.* into v_sub from public.church_subscriptions s
    join public.churches c on (s.church_id = c.id or s.church_id = c."placeId")
    where c.id = v_church_id limit 1 for update of s;
  if v_sub.provider = 'google_play' and v_sub.provider_subscription_id is distinct from p_token_hash
      and v_sub.provider_subscription_id is distinct from p_linked_token_hash
      and (v_sub.auto_renews or v_sub.provider_status in ('SUBSCRIPTION_STATE_ON_HOLD','SUBSCRIPTION_STATE_PAUSED')
        or (v_sub.status in ('active', 'trialing', 'grace_period') and v_sub.current_period_end > now()))
  then return jsonb_build_object('accepted', false); end if;
  if v_purchase.token_hash is not null and v_purchase.token_hash = p_token_hash
      and v_sub.provider is distinct from 'google_play' and v_sub.current_period_end > now() then
    -- A former Play token must not override a newer Fygaro payment.
    return jsonb_build_object('accepted', true, 'state', 'unchanged');
  end if;

  v_status := case when p_access_state in ('active','grace_period') and p_end <= now()
    then 'inactive' else p_access_state end;
  if v_status not in ('active','grace_period','past_due','inactive','cancelled') then
    raise exception 'Invalid Play subscription state' using errcode = '22023';
  end if;
  if v_sub.provider is distinct from 'google_play' and v_sub.current_period_end > now()
    and v_sub.status in ('active','trialing','grace_period') then
    p_end := greatest(p_end, v_sub.current_period_end);
  end if;

  insert into private.google_play_church_purchases(token_hash, checkout_id, observed_at, successful_order_id)
    values (p_token_hash, v_session.id, p_observed_at, p_successful_order_id)
    on conflict (checkout_id) do update set token_hash = excluded.token_hash,
      observed_at = excluded.observed_at,
      successful_order_id = coalesce(excluded.successful_order_id, google_play_church_purchases.successful_order_id);

  insert into public.church_subscriptions(
    church_id, status, plan_code, source, provider, provider_subscription_id, provider_price_id,
    provider_status, billing_state, current_period_start, current_period_end, auto_renews,
    next_charge_at, cancellation_effective_at, updated_at
  ) values (
    coalesce(v_sub.church_id, v_church_id), v_status, v_session.tier_code, 'google_play', 'google_play',
    p_token_hash, p_product_id, p_google_state,
    case when v_status = 'past_due' then 'past_due' when v_status in ('inactive','cancelled') then 'cancelled' else 'paid' end,
    p_start, p_end, p_auto_renews, case when p_auto_renews and v_status = 'active' then p_end end,
    case when p_google_state = 'SUBSCRIPTION_STATE_CANCELED' then p_end end, now()
  ) on conflict (church_id) do update set
    status = excluded.status, plan_code = excluded.plan_code, source = excluded.source,
    provider = excluded.provider, provider_subscription_id = excluded.provider_subscription_id,
    provider_price_id = excluded.provider_price_id, provider_status = excluded.provider_status,
    provider_customer_id = null, billing_currency = null, billing_portal_enabled = false,
    monthly_usd = null, monthly_jmd = null, auto_converts = false,
    billing_state = excluded.billing_state, current_period_start = excluded.current_period_start,
    current_period_end = excluded.current_period_end, auto_renews = excluded.auto_renews,
    next_charge_at = excluded.next_charge_at, cancellation_effective_at = excluded.cancellation_effective_at,
    free_until = null, grace_until = null, updated_at = now()
  returning * into v_sub;

  update public.church_checkout_sessions set status = 'completed', completed_at = coalesce(completed_at, now())
    where id = v_session.id;
  if p_successful_order_id is not null and p_successful_order_id is distinct from v_purchase.successful_order_id
      and v_status in ('active','grace_period') then
    insert into public.church_billing_events(provider, provider_event_id, event_type, church_id, processed_at)
      values ('google_play', p_successful_order_id, 'payment_succeeded', v_sub.church_id, now())
      on conflict (provider, provider_event_id) do nothing;
    if found then
      insert into public.church_subscription_events(church_id, subscription_id, event_type, status, plan_code, period_end, notes)
        values (v_sub.church_id, v_sub.id, 'payment_received', v_status, v_session.tier_code, p_end, 'Verified Google Play payment');
    end if;
  end if;
  return jsonb_build_object('accepted', true, 'state', v_status);
end;
$$;

revoke all on function public.start_google_play_checkout_internal(uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.start_google_play_checkout_internal(uuid,text,text,text) to service_role;
revoke all on function public.apply_google_play_subscription_internal(uuid,text,uuid,text,text,text,text,text,boolean,timestamptz,timestamptz,text,timestamptz,text) from public, anon, authenticated;
grant execute on function public.apply_google_play_subscription_internal(uuid,text,uuid,text,text,text,text,text,boolean,timestamptz,timestamptz,text,timestamptz,text) to service_role;
