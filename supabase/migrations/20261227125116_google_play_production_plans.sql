-- Additive. Existing sessions were restricted to monthly without an offer.
-- Retain the provider lock, membership check and shared entitlement settlement.
begin;
create table private.play_selections (
 checkout_id uuid primary key references public.church_checkout_sessions(id) on delete cascade,
 base_plan text not null check (base_plan in ('monthly','quarterly','annual')),
 offer_id text check (offer_id = 'one-month-free')
);
alter table private.play_selections enable row level security;
revoke all on private.play_selections from public, anon, authenticated, service_role;

create function private.begin_play_plan(p_actor_id uuid,p_church_id text,p_tier_code text,
 p_account_id text,p_base_plan text,p_offer_id text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare session jsonb;
begin
 if auth.role() is distinct from 'service_role' or p_actor_id is null or p_account_id is null
    or not private.play_test_plan_allowed(p_tier_code,p_base_plan,p_offer_id)
 then raise exception 'Invalid Play selection'; end if;
 perform pg_advisory_xact_lock(hashtextextended('web_billing:'||p_church_id,0));
 if exists(select from public.church_subscriptions s join public.churches c
    on s.church_id in (c.id,c."placeId") where c.id=p_church_id and
    (s.auto_renews or s.status='past_due' or greatest(s.free_until,s.grace_until)>now()))
 then raise exception 'Existing church access' using errcode='23514'; end if;
 session:=public.start_google_play_checkout_internal(p_actor_id,p_church_id,p_tier_code,p_account_id);
 insert into private.play_selections values((session->>'sessionId')::uuid,p_base_plan,p_offer_id);
 return session;
end $$;

create function private.settle_play_plan(
 p_checkout_id uuid,p_account_id text,p_actor_id uuid,p_token_hash text,p_linked_token_hash text,
 p_product_id text,p_google_state text,p_access_state text,p_auto_renews boolean,
 p_start timestamptz,p_end timestamptz,p_successful_order_id text,p_observed_at timestamptz,
 p_base_plan text,p_offer_id text,p_is_test boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare prior uuid; chosen private.play_selections; session public.church_checkout_sessions;
begin
 if auth.role() is distinct from 'service_role' or p_is_test is not false
    or p_token_hash is null or p_token_hash !~ '^[a-f0-9]{64}$'
 then raise exception 'Invalid production purchase'; end if;
 select checkout_id into prior from private.google_play_church_purchases
 where token_hash in (p_token_hash,p_linked_token_hash)
 order by (token_hash=p_token_hash) desc limit 1;
 select * into session from public.church_checkout_sessions where id=coalesce(prior,p_checkout_id) and provider='google_play';
 if not found or (p_checkout_id is not null and p_checkout_id<>session.id)
    or not private.play_test_plan_allowed(session.tier_code,p_base_plan,p_offer_id)
 then return jsonb_build_object('accepted',false); end if;
 perform pg_advisory_xact_lock(hashtextextended('web_billing:'||session.church_id,0));
 select * into chosen from private.play_selections where checkout_id=session.id;
 if coalesce(chosen.base_plan,'monthly') is distinct from p_base_plan
    or chosen.offer_id is distinct from p_offer_id
    or (prior is null and exists(select from public.church_subscriptions s join public.churches c
       on s.church_id in (c.id,c."placeId") where c.id=session.church_id and s.provider is distinct from 'google_play'
       and (s.auto_renews or s.status='past_due' or greatest(s.current_period_end,s.free_until,s.grace_until)>now())))
 then return jsonb_build_object('accepted',false); end if;
 return public.apply_google_play_subscription_internal(session.id,p_account_id,p_actor_id,
    p_token_hash,p_linked_token_hash,p_product_id,p_google_state,p_access_state,p_auto_renews,
    p_start,p_end,p_successful_order_id,p_observed_at,null);
end $$;

-- Expose invoker wrappers only. Grant the exact signatures to the backend.
create function public.begin_play_plan(p_actor_id uuid,p_church_id text,p_tier_code text,
 p_account_id text,p_base_plan text,p_offer_id text)
returns jsonb language sql security invoker set search_path='' as $$
 select private.begin_play_plan($1,$2,$3,$4,$5,$6)
$$;
create function public.settle_play_plan(
 p_checkout_id uuid,p_account_id text,p_actor_id uuid,p_token_hash text,p_linked_token_hash text,
 p_product_id text,p_google_state text,p_access_state text,p_auto_renews boolean,
 p_start timestamptz,p_end timestamptz,p_successful_order_id text,p_observed_at timestamptz,
 p_base_plan text,p_offer_id text,p_is_test boolean)
returns jsonb language sql security invoker set search_path='' as $$
 select private.settle_play_plan($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16)
$$;
grant usage on schema private to service_role;
revoke all on function private.begin_play_plan,private.settle_play_plan,public.begin_play_plan,public.settle_play_plan from public,anon,authenticated;
grant execute on function private.begin_play_plan,private.settle_play_plan,public.begin_play_plan,public.settle_play_plan to service_role;
commit;
