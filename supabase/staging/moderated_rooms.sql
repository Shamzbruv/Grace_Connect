-- Coordinated cutover. Existing room history remains in place, with no raw client access.
begin;
create schema if not exists room_guard;
revoke all on schema room_guard from public,anon,authenticated;
create table room_guard.aliases(
 actor uuid not null,room uuid not null,alias text not null default ('Grace '||upper(left(gen_random_uuid()::text,8))),
 primary key(actor,room),unique(room,alias));
create table room_guard.posts(
 id uuid primary key default gen_random_uuid(),room uuid not null,actor uuid not null,
 body text not null,created_at timestamptz not null default now(),
 state text not null default 'pending' check(state in ('pending','approved','removed')),
 foreign key(actor,room) references room_guard.aliases(actor,room));
create index on room_guard.posts(room,created_at desc);
create index on room_guard.posts(actor,created_at desc);
create table room_guard.blocks(actor uuid,subject uuid,primary key(actor,subject));
create table room_guard.reports(id uuid primary key default gen_random_uuid(),post uuid not null,reporter uuid not null,
 evidence text not null,reason text not null,created_at timestamptz not null default now(),resolved_at timestamptz,unique(post,reporter));
create table room_guard.moderators(actor uuid primary key, developer_id uuid unique not null);
create table room_guard.suspended(actor uuid primary key, post uuid not null);
create table room_guard.decisions(
 id bigint generated always as identity primary key, actor uuid not null,
 post uuid, staff uuid, action text not null,created_at timestamptz default clock_timestamp(),
 check(num_nonnulls(post,staff)=1));
-- Only the verified, previously pinned platform owner can delegate. Staff grants
-- bind to both the auth ID and the exact developer account, never just a role.
create view room_guard.verified_staff as
 select d.user_id actor,d.id developer_id,d.email, d.developer_role,
  (o.actor is not null and d.developer_role='super_developer') as is_owner
 from public.developer_accounts d join auth.users a on a.id=d.user_id
 join public.users u on u.id=d.user_id
 left join private.launch_operator o on o.actor=d.user_id and o.developer_id=d.id
 where d.status='active' and d.developer_role in ('super_developer','security_admin','content_moderator','support_developer')
 and a.deleted_at is null and not coalesce(a.is_anonymous,false)
 and lower(a.email)=lower(d.email) and a.email_confirmed_at is not null
 and (a.banned_until is null or a.banned_until<=now()) and u."accountState"='active'
 and not exists(select from room_guard.suspended s where s.actor=d.user_id);
do $$
declare initial room_guard.verified_staff;
begin
 select * into strict initial from room_guard.verified_staff where is_owner;
 insert into room_guard.moderators values(initial.actor,initial.developer_id);
 insert into room_guard.decisions(actor,staff,action) values(initial.actor,initial.actor,'initial_owner');
end $$;
revoke all on all tables in schema room_guard from public,anon,authenticated;
do $$
declare t text;
begin
 foreach t in array array['aliases','posts','blocks','reports','moderators','suspended','decisions'] loop
  execute format('alter table room_guard.%I enable row level security',t);
 end loop;
end $$;
revoke all on public.grace_room_messages,public.grace_room_participants from public,anon,authenticated;
revoke insert,update,delete,truncate on public.grace_rooms from public,anon,authenticated;
revoke execute on function public.touch_grace_room_presence(uuid),public.leave_grace_room(uuid),
 public.join_grace_room(uuid),public.grace_room_anonymous_name(uuid,text),public.delete_expired_grace_room_messages()
 from public,anon,authenticated;
-- No delete events with replica identity or historical rows in client feeds.
do $$
declare t text;
begin
 for t in select tablename from pg_publication_tables where pubname='supabase_realtime'
  and schemaname='public' and tablename in ('grace_room_messages','grace_room_participants') loop
  execute format('alter publication supabase_realtime drop table public.%I',t);
 end loop;
end $$;

create function room_guard.participate(op text,r uuid,msg uuid,content text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); p room_guard.posts; result jsonb; cleaned text; mod boolean; is_owner boolean; staff_id uuid; dev_id uuid;
begin
 if u is null or not exists(select from auth.users a join public.users b on b.id=a.id
     where a.id=u and not coalesce(a.is_anonymous,false) and a.deleted_at is null
     and (a.banned_until is null or a.banned_until<=now()) and a.confirmed_at is not null
     and b."accountState"='active') or exists(select from room_guard.suspended where actor=u)
 then raise exception 'Active verified account required'; end if;
 if op in ('appoint','revoke','approve','reject','remove','suspend','reinstate') then
  perform pg_advisory_xact_lock(hashtextextended('room_guard.decisions',0));
 end if;
 select v.is_owner into is_owner from room_guard.moderators m
 join room_guard.verified_staff v using(actor,developer_id) where m.actor=u;
 mod:=found;
 if op='can_review' then return to_jsonb(mod); end if;
 if op='desk' and mod then return jsonb_build_object('owner',is_owner); end if;
 if op='roster' and is_owner then
   select coalesce(jsonb_agg(x),'[]') into result from (
    select m.developer_id as id,coalesce(d.email,'Deactivated account') email,
     m.actor=u as owner, v.actor is not null as active
    from room_guard.moderators m left join public.developer_accounts d on m.developer_id=d.id
    left join room_guard.verified_staff v on v.actor=m.actor and v.developer_id=m.developer_id
    order by m.actor=u desc,d.email) x;
   return result;
 end if;
 if op in ('appoint','revoke') and is_owner then
  if op='appoint' then
   select v.actor,v.developer_id into strict staff_id,dev_id from room_guard.verified_staff v
    where lower(v.email)=lower(btrim(content)) and v.actor<>u and v.developer_role<>'super_developer';
   insert into room_guard.moderators values(staff_id,dev_id);
  else
   delete from room_guard.moderators where developer_id=msg and actor<>u returning actor into strict staff_id;
  end if;
  insert into room_guard.decisions(actor,staff,action) values(u,staff_id,op);
  return 'true';
 end if;
 if op='history' and mod then
   select coalesce(jsonb_agg(x),'[]') into result from (
    select d.id,d.action,d.created_at,d.post,
     case when d.actor=u then 'You' when is_owner then coalesce(a.email,'Former moderator')
       else 'Moderator' end as reviewer,
     case when is_owner then t.email end as staff
    from room_guard.decisions d left join public.developer_accounts a on a.user_id=d.actor
    left join public.developer_accounts t on t.user_id=d.staff
    order by d.id desc limit 200) x;
   return result;
 end if;
 if op='suspensions' and is_owner then
   select coalesce(jsonb_agg(s.post),'[]') into result from room_guard.suspended s;
   return result;
 end if;
 if op='reinstate' and is_owner then
   delete from room_guard.suspended where post=msg and actor<>u returning actor into strict staff_id;
   insert into room_guard.decisions(actor,post,action) values(u,msg,op);
   return 'true';
 end if;
 if op in ('queue','approved') and mod then
   select coalesce(jsonb_agg(x),'[]') into result from (
    select m.id,m.room,m.body,m.created_at,m.state,
     exists(select from room_guard.suspended where actor=m.actor) suspended,
     (select jsonb_agg(reason) from room_guard.reports where post=m.id and resolved_at is null) reasons
    from room_guard.posts m where m.actor<>u and (
     (op='queue' and ((m.state='pending' and m.created_at>now()-interval '24 hours') or
      exists(select from room_guard.reports where post=m.id and resolved_at is null)))
     or (op='approved' and m.state='approved' and m.created_at>now()-interval '24 hours'
       and (msg is null or m.id=msg)))
    order by m.state='approved' desc,m.created_at limit 100) x;
   return result;
 end if;
 if op in ('approve','reject','remove','suspend') and mod then
   select * into strict p from room_guard.posts where id=msg and actor<>u and state<>'removed' for update;
   if (op='approve' and (p.created_at<=now()-interval '24 hours'
     or exists(select from room_guard.suspended where actor=p.actor)
     or (p.state='approved' and not exists(select from room_guard.reports where post=msg and resolved_at is null))))
     or (op='reject' and p.state<>'pending') or (op='remove' and p.state<>'approved')
    then raise exception 'No longer eligible'; end if;
   if op='suspend' then
    if exists(select from room_guard.moderators where actor=p.actor) then raise exception 'Revoke staff access first';end if;
    insert into room_guard.suspended values(p.actor,msg);
    update room_guard.posts set state='removed' where actor=p.actor;
   else
    update room_guard.posts set state=case when op='approve' then 'approved' else 'removed' end where id=msg;
   end if;
   update room_guard.reports set resolved_at=now() where resolved_at is null and
    (post=msg or (op='suspend' and post in (select id from room_guard.posts where actor=p.actor)));
   insert into room_guard.decisions(actor,post,action) values(u,msg,op);
   return 'true';
 end if;
 if op='locate' then select room into r from room_guard.posts where id=msg; end if;
 if r is null or r::text !~ '^10000000-0000-0000-0000-0000000000(0[1-9]|10)$'
    or not exists(select from public.grace_rooms where id=r and is_platform_room and status='open')
 then raise exception 'Room unavailable'; end if;
 if op='join' then
  insert into room_guard.aliases(actor,room) values(u,r) on conflict(actor,room) do nothing;
  perform public.touch_grace_room_presence(r);
  return to_jsonb((select alias from room_guard.aliases where actor=u and room=r));
 elsif op='leave' then perform public.leave_grace_room(r); return 'true'; end if;
 if not exists(select from room_guard.aliases where actor=u and room=r)
 then raise exception 'Join first'; end if;
 if op='send' then
  perform pg_advisory_xact_lock(hashtextextended('room:'||u::text,0));
  cleaned:=regexp_replace(lower(translate(content,chr(8203)||chr(8204)||chr(8205)||chr(65279),'')),'[[:space:][:punct:][:cntrl:]]+','','g');
  if content is null or length(content)>2000 or length(cleaned)=0 or content like '%@%'
    or cleaned ~ '(https?|www|[0-9]{7}|killyourself|godie|send(me)?nudes|iwillkillyou|send(me)?money|dmme|whatsapp|telegram)'
    or exists(select from room_guard.posts where actor=u and created_at>clock_timestamp()-interval '3 seconds')
    or (select count(*) from room_guard.posts where actor=u and created_at>now()-interval '1 hour')>=30
  then raise exception 'Check content or slow down'; end if;
  insert into room_guard.posts(room,actor,body) values(r,u,btrim(content));
  return 'true';
 end if;
 if op not in ('feed','report','block','locate') or op is null then raise exception 'Forbidden'; end if;
 -- One visibility predicate shared by feeds, deep links, reporting and blocking.
 with visible as (
  select m.id,m.actor,m.room as room_id,m.body,m.created_at,m.created_at+interval '24 hours' expires_at,
    a.alias,m.actor=u as mine,m.state='pending' as pending
  from room_guard.posts m join room_guard.aliases a on a.actor=m.actor and a.room=m.room
  where m.room=r and (op='feed' or m.id=msg) and m.created_at>now()-interval '24 hours'
    and (m.state='approved' or (m.actor=u and m.state='pending'))
    and not exists(select from room_guard.suspended where actor=m.actor)
    and not exists(select from room_guard.blocks b where (b.actor=u and b.subject=m.actor) or (b.subject=u and b.actor=m.actor))
    and not exists(select from public.user_blocks b where (b.blocker_id=u::text and b.blocked_user_id=m.actor::text)
          or (b.blocked_user_id=u::text and b.blocker_id=m.actor::text))
    order by m.created_at desc limit 200
 ) select coalesce(jsonb_agg(to_jsonb(v)-'actor' order by v.created_at),'[]') into result from visible v;
 if op='feed' then return result; end if;
 if jsonb_array_length(result)<>1 then raise exception 'Unavailable'; end if;
 if op='locate' then return to_jsonb(r); end if;
 select * into strict p from room_guard.posts where id=msg and actor<>u and state='approved' for update;
 if op='block' then
  insert into room_guard.blocks values(u,p.actor) on conflict do nothing;
 else
  if content is null or content not in ('Harassment or bullying','Hate speech','Nudity or sexual content','Violence or threats',
   'Scam or fraud','Spam','False information','Inappropriate language','Impersonation','Other reason')
  then raise exception 'Choose a reason'; end if;
  insert into room_guard.reports(post,reporter,evidence,reason) values(msg,u,p.body,content) on conflict do nothing;
 end if;
 return 'true';
end $$;
create function public.grace_participate(op text,r uuid default null,msg uuid default null,content text default null)
returns jsonb language sql security invoker set search_path='' as $$
 select room_guard.participate(op,r,msg,content)
$$;
revoke all on function public.grace_participate,room_guard.participate from public,anon;
grant usage on schema room_guard to authenticated;
grant execute on function public.grace_participate,room_guard.participate to authenticated;
commit;
