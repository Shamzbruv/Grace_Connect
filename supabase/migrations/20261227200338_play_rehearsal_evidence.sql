-- Additive and isolated. No changes to customer entitlements or production checkout.
begin;
create table private.launch_operator(
 singleton boolean primary key default true check(singleton),
 actor uuid unique not null, developer_id uuid unique not null
);
-- Pin the already verified unique super developer, never a profile name or a Play email.
do $$
declare owner_row record;
begin
 -- A fresh empty test database must remain unconfigured and deny all lab access.
 if not exists(select from public.developer_accounts where status='active' and developer_role='super_developer') then return;end if;
 select d.user_id,d.id into strict owner_row from public.developer_accounts d
 where d.status='active' and d.developer_role='super_developer';
 if not exists(select from auth.users a join public.developer_accounts d on d.user_id=a.id
  join public.users u on u.id=a.id where a.id=owner_row.user_id and d.id=owner_row.id
  and lower(a.email)=lower(d.email) and a.email_confirmed_at is not null and a.deleted_at is null
  and not coalesce(a.is_anonymous,false) and u."accountState"='active'
  and (a.banned_until is null or a.banned_until<=now())) then raise exception 'Verified platform owner required';end if;
 insert into private.launch_operator(actor,developer_id) values(owner_row.user_id,owner_row.id);
end $$;
create table private.play_license_events(
 id bigint generated always as identity primary key,
 checkout uuid not null references private.google_play_test_checkouts(id) on delete cascade,
 observed timestamptz not null, state text not null, google_state text not null,
 expires_at timestamptz, renews boolean, acknowledged boolean not null,
 trial_phase boolean, source text not null check(source in ('client','rtdn')),
 unique(checkout,observed)
);
alter table private.launch_operator enable row level security;
alter table private.play_license_events enable row level security;
revoke all on private.launch_operator,private.play_license_events from public,anon,authenticated,service_role;

create function private.play_lab_status(actor_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare church constant text:='church_ebe10d6cacb74f7e8ca7f378f4b3b319';
 ctx jsonb; last_order private.google_play_test_checkouts; ack boolean; blocked boolean;
begin
 if auth.role() is distinct from 'service_role' or not exists(
  select from private.launch_operator o join public.developer_accounts d on d.id=o.developer_id and d.user_id=o.actor
  join auth.users a on a.id=o.actor join public.users u on u.id=a.id
  where o.actor=actor_id and d.status='active' and d.developer_role='super_developer' and u."accountState"='active'
   and lower(a.email)=lower(d.email) and a.email_confirmed_at is not null and a.deleted_at is null
   and (a.banned_until is null or a.banned_until<=now()) and not coalesce(a.is_anonymous,false))
 then raise exception 'Forbidden' using errcode='42501';end if;
 ctx:=public.get_web_subscription_portal_context_internal(actor_id);
 if ctx->>'churchId' is distinct from church or ctx#>>'{calculatedTier,tierCode}' is distinct from 'tier_0_50'
 then raise exception 'Church or tier changed';end if;
 select * into last_order from private.google_play_test_checkouts t where t.church_id=church and t.requested_by=actor_id
  and t.token_hash is not null order by t.observed_at desc limit 1;
 ack:=exists(select from private.play_license_events e where e.checkout=last_order.id and e.acknowledged);
 blocked:=exists(select from private.google_play_test_checkouts t where t.church_id=church
  and ((t.token_hash is null and t.created_at>now()-interval '5 minutes') or
       t.state in ('pending','past_due') or (t.state in ('active','grace_period') and (t.auto_renews or t.expires_at>now()))));
 return jsonb_build_object('permitted',true,'churchId',church,'liveStatus',ctx#>>'{subscription,status}',
   'canStart',not blocked and ctx#>>'{subscription,status}'='trialing' and coalesce(ctx#>>'{subscription,autoRenews}','false')='false',
   'trialPhase',(select e.trial_phase from private.play_license_events e where e.checkout=last_order.id order by observed desc limit 1),
   'state',last_order.google_state,'acknowledged',ack,'autoRenews',last_order.auto_renews,'expiresAt',last_order.expires_at,
   'entitled',coalesce(ack and last_order.state in ('active','grace_period') and last_order.expires_at>now(),false));
end $$;

create function private.begin_play_lab(p_actor_id uuid,p_church_id text,p_tier_code text,p_account_id text,p_base_plan text,p_offer_id text)
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform pg_advisory_xact_lock(hashtextextended('play_test:'||p_church_id,0));
 if p_offer_id is distinct from 'one-month-free' or (private.play_lab_status(p_actor_id)->>'canStart') is distinct from 'true'
 then raise exception 'Restore existing test purchases or check the eligible free trial.' using errcode='23514';end if;
 return public.start_google_play_test_internal(p_actor_id,p_church_id,p_tier_code,p_account_id,p_base_plan,p_offer_id);
end $$;

create function private.record_play_lab(p_hash text,p_observed timestamptz,p_ack boolean,p_trial boolean,p_source text)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Forbidden';end if;
 insert into private.play_license_events(checkout,observed,state,google_state,expires_at,renews,acknowledged,trial_phase,source)
 select t.id,t.observed_at,t.state,t.google_state,t.expires_at,t.auto_renews,p_ack,p_trial,p_source
 from private.google_play_test_checkouts t join private.launch_operator o on o.actor=t.requested_by
 where t.token_hash=p_hash and t.observed_at=p_observed and t.church_id='church_ebe10d6cacb74f7e8ca7f378f4b3b319'
 on conflict do nothing;
 return found;
end $$;
create function public.play_lab_status(actor_id uuid) returns jsonb language sql security invoker set search_path='' as $$
 select private.play_lab_status(actor_id)
$$;
create function public.begin_play_lab(p_actor_id uuid,p_church_id text,p_tier_code text,p_account_id text,p_base_plan text,p_offer_id text)
returns jsonb language sql security invoker set search_path='' as $$
 select private.begin_play_lab($1,$2,$3,$4,$5,$6)
$$;
create function public.record_play_lab(p_hash text,p_observed timestamptz,p_ack boolean,p_trial boolean,p_source text)
returns boolean language sql security invoker set search_path='' as $$
 select private.record_play_lab($1,$2,$3,$4,$5)
$$;
revoke all on function private.play_lab_status,private.begin_play_lab,private.record_play_lab,public.play_lab_status,public.begin_play_lab,public.record_play_lab from public,anon,authenticated;
grant usage on schema private to service_role;
grant execute on function private.play_lab_status,private.begin_play_lab,private.record_play_lab,public.play_lab_status,public.begin_play_lab,public.record_play_lab to service_role;
commit;
