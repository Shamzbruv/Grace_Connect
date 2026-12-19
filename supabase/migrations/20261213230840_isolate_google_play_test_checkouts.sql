-- Keep Play license-test activity separate from subscriptions, revenue,
-- and the checkout locks used by Fygaro and production Google Play.
create function private.play_test_plan_allowed(tier text, plan text, offer text)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce(
    (offer is null or offer = 'one-month-free') and
    tier in ('tier_0_50','tier_51_100','tier_101_150','tier_151_200','tier_201_300',
             'tier_301_400','tier_401_500','tier_501_700','tier_701_900','tier_901_1000')
    and (plan in ('monthly','quarterly') or (plan = 'annual' and
      tier in ('tier_0_50','tier_51_100','tier_101_150','tier_151_200','tier_201_300'))),
    false)
$$;
revoke all on function private.play_test_plan_allowed(text,text,text) from public, anon, authenticated;

create table private.google_play_test_checkouts (
  id uuid primary key default gen_random_uuid(),
  church_id text not null check (church_id = 'church_ebe10d6cacb74f7e8ca7f378f4b3b319'),
  requested_by uuid not null,
  account_hash text not null check (account_hash ~ '^[a-f0-9]{64}$'),
  tier_code text not null,
  base_plan text not null,
  offer_id text,
  created_at timestamptz not null default now(),
  token_hash text unique check (token_hash ~ '^[a-f0-9]{64}$'),
  observed_at timestamptz,
  state text,
  google_state text,
  expires_at timestamptz,
  auto_renews boolean,
  check (private.play_test_plan_allowed(tier_code, base_plan, offer_id))
);
alter table private.google_play_test_checkouts enable row level security;
revoke all on private.google_play_test_checkouts from public, anon, authenticated, service_role;
create index google_play_test_actor_time on private.google_play_test_checkouts(requested_by,created_at);

create function public.start_google_play_test_internal(
  p_actor_id uuid, p_church_id text, p_tier_code text, p_account_id text,
  p_base_plan text, p_offer_id text
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  ctx jsonb;
  checkout uuid;
begin
  if auth.role() is distinct from 'service_role' or p_actor_id is null
      or p_church_id is distinct from 'church_ebe10d6cacb74f7e8ca7f378f4b3b319' then
    raise exception 'Test checkout unavailable' using errcode = '42501';
  end if;
  ctx := public.get_web_subscription_portal_context_internal(p_actor_id);
  if ctx->>'churchId' is distinct from p_church_id
     or not exists (select 1 from public.churches where id=p_church_id and church_status='approved')
     or ctx#>>'{calculatedTier,tierCode}' is distinct from p_tier_code
     or not private.play_test_plan_allowed(p_tier_code,p_base_plan,p_offer_id)
     or p_account_id is null or p_account_id !~ '^[a-f0-9]{64}$' then
    raise exception 'Invalid test church or plan' using errcode = '22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('play_test:' || p_church_id, 0));
  -- The sole active-access exception is an existing church trial.
  if exists (
    select 1 from public.church_subscriptions s join public.churches c
      on s.church_id=c.id or s.church_id=c."placeId"
    where c.id=p_church_id and (s.auto_renews or s.provider='google_play' or
      (s.status in ('active','grace_period') and
       greatest(s.current_period_end,s.free_until,s.grace_until)>now()))
  ) then
    raise exception 'This church already has a subscription' using errcode='23514';
  end if;
  if (select count(*) from private.google_play_test_checkouts
      where requested_by=p_actor_id and created_at>now()-interval '1 hour') >= 10 then
    raise exception 'Too many test checkout requests' using errcode='54000';
  end if;
  insert into private.google_play_test_checkouts(church_id,requested_by,account_hash,tier_code,base_plan,offer_id)
    values(p_church_id,p_actor_id,p_account_id,p_tier_code,p_base_plan,p_offer_id) returning id into checkout;
  return jsonb_build_object('sessionId',checkout);
end;
$$;

create function public.apply_google_play_test_internal(
  p_checkout_id uuid, p_account_id text, p_actor_id uuid, p_token_hash text,
  p_product_id text, p_google_state text, p_access_state text, p_auto_renews boolean,
  p_end timestamptz, p_observed_at timestamptz, p_test_church_id text,
  p_base_plan text, p_offer_id text, p_is_test boolean
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  rec private.google_play_test_checkouts;
begin
  if auth.role() is distinct from 'service_role' then
    raise exception 'Service role required' using errcode='42501';
  end if;
  if p_is_test is not true or p_test_church_id is distinct from 'church_ebe10d6cacb74f7e8ca7f378f4b3b319'
    or p_observed_at is null or p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$'
    or p_access_state is null or p_access_state not in ('active','grace_period','inactive','pending','past_due','cancelled')
    or (p_access_state in ('active','grace_period') and (p_end is null or p_end<=p_observed_at)) then
    return jsonb_build_object('accepted',false);
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('play_test:' || p_test_church_id, 0));
  select * into rec from private.google_play_test_checkouts where token_hash=p_token_hash for update;
  if not found then
    select * into rec from private.google_play_test_checkouts where id=p_checkout_id for update;
    if not found or rec.token_hash is not null or p_account_id is distinct from rec.account_hash then
      return jsonb_build_object('accepted',false);
    end if;
  end if;
  if rec.church_id is distinct from p_test_church_id
    or not exists (select 1 from public.churches where id=rec.church_id and church_status='approved')
    or (p_actor_id is not null and p_actor_id is distinct from rec.requested_by)
    or (p_account_id is not null and p_account_id is distinct from rec.account_hash)
    or (p_checkout_id is not null and p_checkout_id is distinct from rec.id)
    or p_product_id is distinct from 'grace_connect_' || rec.tier_code
    or p_base_plan is distinct from rec.base_plan or p_offer_id is distinct from rec.offer_id then
    return jsonb_build_object('accepted',false);
  end if;
  if rec.observed_at >= p_observed_at then
    return jsonb_build_object('accepted',true,'state','unchanged');
  end if;
  update private.google_play_test_checkouts set token_hash=p_token_hash,observed_at=p_observed_at,
    state=p_access_state,google_state=p_google_state,expires_at=p_end,auto_renews=p_auto_renews
    where id=rec.id;
  return jsonb_build_object('accepted',true,'state',p_access_state);
end;
$$;

revoke all on function public.start_google_play_test_internal(uuid,text,text,text,text,text)
  from public, anon, authenticated;
revoke all on function public.apply_google_play_test_internal(uuid,text,uuid,text,text,text,text,boolean,timestamptz,timestamptz,text,text,text,boolean)
  from public, anon, authenticated;
grant execute on function public.start_google_play_test_internal(uuid,text,text,text,text,text) to service_role;
grant execute on function public.apply_google_play_test_internal(uuid,text,uuid,text,text,text,text,boolean,timestamptz,timestamptz,text,text,text,boolean) to service_role;
