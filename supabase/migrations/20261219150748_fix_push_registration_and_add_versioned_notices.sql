CREATE OR REPLACE FUNCTION public.register_push_device(p_token text, p_platform text, p_app_version text DEFAULT NULL::text, p_topics text[] DEFAULT '{}'::text[], p_installation_id uuid DEFAULT NULL::uuid, p_unregister_secret text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  actor_id uuid := auth.uid();
  clean_token text := nullif(trim(coalesce(p_token, '')), '');
  clean_platform text := coalesce(
    lower(nullif(trim(coalesce(p_platform, '')), '')),
    'unknown'
  );
  clean_installation_id uuid := p_installation_id;
  clean_unregister_secret text := nullif(trim(coalesce(p_unregister_secret, '')), '');
  requested_topics text[];
  clean_topics text[];
  registration_id uuid;
begin
  if actor_id is null then
    raise exception 'Not authenticated';
  end if;

  if clean_token is null or char_length(clean_token) < 20 or char_length(clean_token) > 4096 then
    raise exception 'Invalid push token.';
  end if;

  if clean_installation_id is null then
    raise exception 'Installation id is required.';
  end if;

  if clean_unregister_secret is null
     or char_length(clean_unregister_secret) < 20
     or char_length(clean_unregister_secret) > 512 then
    raise exception 'Invalid installation secret.';
  end if;

  if clean_platform not in ('android', 'ios', 'macos', 'windows', 'linux', 'web', 'unknown') then
    clean_platform := 'unknown';
  end if;

  select coalesce(array_agg(topic order by topic), '{}'::text[])
    into requested_topics
  from (
    select distinct trim(candidate) as topic
    from unnest(coalesce(p_topics, '{}'::text[])) as candidate
    where trim(candidate) ~ '^[A-Za-z0-9_~%.-]+$' and length(trim(candidate)) <= 900
    limit 64
  ) allowed_topics;

  -- p_topics expresses notification preferences, never authorization. Only
  -- topics derived from the caller's identity and active membership survive.
  -- Church aliases are accepted because released clients may carry either the
  -- churches.id or churches.placeId representation.
  with active_church_keys as (
    select distinct nullif(trim(church_key), '') as church_key
    from public.church_memberships cm
    left join public.churches c
      on c.id = cm.church_id or c."placeId" = cm.church_id
    cross join lateral unnest(array[
      cm.church_id,
      c.id,
      c."placeId"
    ]::text[]) as church_key
    where cm.user_id = actor_id
      and cm.membership_status = 'active'
      and nullif(trim(church_key), '') is not null
  ), allowed_requested_topics as (
    select requested_topic as topic
    from unnest(requested_topics) as requested_topic
    where requested_topic = 'graceconnect_all'
       or requested_topic = 'user_' || actor_id::text
       or exists (
         select 1
         from active_church_keys ack
         where requested_topic = any(array[
           'church_' || ack.church_key,
           'church_' || ack.church_key || '_events',
           'church_' || ack.church_key || '_updates',
           'church_' || ack.church_key || '_devotionals',
           'church_' || ack.church_key || '_quiz',
           'church_' || ack.church_key || '_community',
           'church_' || ack.church_key || '_prayers'
         ]::text[])
       )
       or exists (
         select 1
         from public.church_memberships cm
         left join public.churches c
           on c.id = cm.church_id or c."placeId" = cm.church_id
         cross join lateral unnest(array[
           cm.church_id,
           c.id,
           c."placeId"
         ]::text[]) as church_key
         where cm.user_id = actor_id
           and cm.membership_status = 'active'
           and requested_topic = 'church_' || church_key || '_leaders'
           and public.can_manage_church_members(cm.church_id)
       )
  )
  select coalesce(array_agg(distinct topic order by topic), '{}'::text[])
    into clean_topics
  from allowed_requested_topics;

  -- A Firebase token can survive an app-data reset while the installation id
  -- changes. Possession of the current token under an authenticated session is
  -- sufficient to retire that obsolete row before the exact-install upsert.
  delete from public.push_device_registrations
   where token = clean_token
     and installation_id <> clean_installation_id;

  insert into public.push_device_registrations (
    user_id,
    installation_id,
    token,
    unregister_secret_hash,
    platform,
    app_version,
    topics,
    enabled,
    last_seen_at,
    updated_at
  )
  values (
    actor_id,
    clean_installation_id,
    clean_token,
    md5(clean_unregister_secret),
    clean_platform,
    nullif(left(trim(coalesce(p_app_version, '')), 80), ''),
    clean_topics,
    true,
    now(),
    now()
  )
  on conflict (installation_id) do update
    set user_id = excluded.user_id,
        token = excluded.token,
        unregister_secret_hash = excluded.unregister_secret_hash,
        platform = excluded.platform,
        app_version = excluded.app_version,
        topics = excluded.topics,
        enabled = true,
        last_seen_at = now(),
        updated_at = now()
  returning id into registration_id;

  return registration_id;
end;
$function$
;
create table public.gc_notices(
 id uuid primary key default gen_random_uuid(), doc text not null, version text not null,
 title text not null, summary text not null, path text, build int, created_at timestamptz not null default now(),
 author uuid default auth.uid(), unique(doc,version), unique(build)
);
create table public.gc_receipts(
 notice uuid references public.gc_notices on delete cascade,
 account uuid references public.users on delete cascade, opened timestamptz, acknowledged timestamptz,
 primary key(notice,account)
);
create table public.gc_deliveries(
 notice uuid references public.gc_notices on delete cascade,
 device uuid references public.push_device_registrations on delete cascade,
 account uuid not null, status text default 'queued', lease timestamptz, primary key(notice,device)
);
alter table public.gc_notices enable row level security;
alter table public.gc_receipts enable row level security;
alter table public.gc_deliveries enable row level security;
revoke all on public.gc_notices,public.gc_receipts,public.gc_deliveries from public,anon,authenticated;
grant select,update on public.gc_deliveries to service_role;

create function public.gc_notice_console() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 perform public.require_developer(array['super_developer']);
 return jsonb_build_object(
 'devices',(select count(*) from public.push_device_registrations where enabled),
 'policies',(select jsonb_agg(jsonb_build_object('key',document_key,'title',title,'version',document_version,'path',content_url) order by title) from public.policy_documents where is_active and content_url ~ '^[a-z0-9-]+[.]html$'),
 'history',(select jsonb_agg(h order by created_at desc) from (
 select n.id,n.title,n.version,n.created_at,n.build,
 (select count(*) from public.gc_receipts where notice=n.id) accounts,
 (select count(*) from public.gc_receipts where notice=n.id and acknowledged is not null) acknowledged,
 (select count(*) from public.gc_deliveries where notice=n.id and status='sent') sent,
 (select count(*) from public.gc_deliveries where notice=n.id and (status in ('queued','failed') or (status='sending' and lease<now()))) pending
 from public.gc_notices n order by created_at desc limit 100) h));
end $$;

create function public.gc_publish_notice(p_doc text,p_version text,p_summary text,p_build int default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare n public.gc_notices; d public.policy_documents;
begin
 perform public.require_developer(array['super_developer']);
 if p_version !~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,47}$' or length(trim(p_summary)) not between 5 and 200 then raise exception 'Check version and summary'; end if;
 if p_doc='android' then
  if p_build is null or p_build<1 then raise exception 'Supply a published Android build'; end if;
  insert into public.gc_notices(doc,version,summary,title,build) values('android',p_version,trim(p_summary),'Grace Connect update available',p_build) returning * into n;
 else
  select * into strict d from public.policy_documents where document_key=p_doc and is_active and document_version=p_version and content_url ~ '^[a-z0-9-]+[.]html$';
  insert into public.gc_notices(doc,version,summary,title,path) values(p_doc,p_version,trim(p_summary),d.title,d.content_url) returning * into n;
  insert into public.gc_receipts(notice,account) select n.id,id from public.users;
  insert into public.notifications(user_id,actor_name,type,title,body,entity_table,entity_id,route)
  select account,'Grace Connect','policy_update',n.title,n.summary,'gc_notices',n.id::text,'/policy-updates' from public.gc_receipts where notice=n.id;
 end if;
 insert into public.gc_deliveries(notice,device,account)
 select n.id,r.id,r.user_id from public.push_device_registrations r where r.enabled and
 ((n.build is null and exists(select 1 from public.gc_receipts where notice=n.id and account=r.user_id))
 or (r.platform='android' and substring(r.app_version from '[+]([0-9]{1,10})$')::bigint<n.build));
 return n.id;
end $$;

create function public.gc_my_policies() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'title',n.title,'version',n.version,'summary',n.summary,'path',n.path,'ack',r.acknowledged,'current',exists(select 1 from public.policy_documents d where d.document_key=n.doc and d.document_version=n.version and d.content_url=n.path and d.is_active)) order by n.created_at desc),'[]'::jsonb)
 from public.gc_receipts r join public.gc_notices n on r.notice=n.id where r.account=auth.uid()
$$;
create function public.gc_read_policy(p_id uuid,p_ack boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 update public.gc_receipts r set opened=coalesce(opened,now()),acknowledged=case when p_ack then coalesce(acknowledged,now()) else acknowledged end
 where notice=p_id and account=auth.uid() and (not p_ack or opened is not null)
 and exists(select 1 from public.gc_notices n join public.policy_documents d on d.document_key=n.doc and d.document_version=n.version and d.content_url=n.path and d.is_active where n.id=p_id);
 if not found then raise exception 'Open the current document first'; end if;
 if p_ack then update public.notifications set is_read=true where user_id=auth.uid() and entity_table='gc_notices' and entity_id=p_id::text; end if;
end $$;

create function public.gc_claim_push(p_id uuid) returns table(device uuid,token text,title text,body text,android boolean,lease timestamptz)
language sql security definer set search_path='' as $$
 with batch as (
 select q.device,r.token,n.title,n.summary,n.build,
 r.enabled and r.user_id=q.account and (n.build is null or (r.platform='android' and substring(r.app_version from '[+]([0-9]{1,10})$')::bigint<n.build)) eligible
 from public.gc_deliveries q join public.gc_notices n on n.id=q.notice join public.push_device_registrations r on r.id=q.device
 where q.notice=p_id and (q.status in ('queued','failed') or (q.status='sending' and q.lease<now()))
 order by q.status desc,q.device limit 40 for update of q skip locked
 ), reserved as (
 update public.gc_deliveries q set status=case when b.eligible then 'sending' else 'skipped' end,lease=now()+interval '5 minutes'
 from batch b where q.notice=p_id and q.device=b.device returning q.device,b.token,b.title,b.summary,b.build is not null android,q.lease,b.eligible
 ) select device,token,title,summary,android,lease from reserved where eligible
$$;
revoke execute on function public.gc_claim_push(uuid) from public,anon,authenticated;
grant execute on function public.gc_claim_push(uuid) to service_role;
revoke execute on function public.gc_notice_console(),public.gc_publish_notice(text,text,text,int),public.gc_my_policies(),public.gc_read_policy(uuid,boolean) from public,anon;
grant execute on function public.gc_notice_console(),public.gc_publish_notice(text,text,text,int),public.gc_my_policies(),public.gc_read_policy(uuid,boolean) to authenticated;

