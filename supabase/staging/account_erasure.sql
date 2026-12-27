-- Install in an isolated clone after moderated_rooms.sql. No automatic processing
-- of legacy requests. The operator passes a request ID, never a user ID.
begin;
create table private.erasure_jobs(
 request_id uuid primary key, actor uuid unique, phase text not null check(phase in ('quarantine','waiting','auth','complete')),
 after_at timestamptz, completed_at timestamptz);
alter table private.erasure_jobs enable row level security;
revoke all on private.erasure_jobs from public,anon,authenticated,service_role;
revoke insert,update,delete on public.account_deletion_requests from public,anon,authenticated;

-- Prevent a cascading Auth delete from erasing church history and other people's replies.
-- These references are nulled in the same transaction as scrubbing the attribution.
alter table public.announcements alter column author_id drop not null;
alter table public.community_posts alter column author_id drop not null;
alter table public.community_comments alter column author_id drop not null;
alter table public.monthly_quiz_winners alter column member_id drop not null;

create function private.erase_step(req uuid,step text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare j private.erasure_jobs; u uuid; media jsonb;
begin
 if auth.role() is distinct from 'service_role' or req is null then raise exception 'Forbidden'; end if;
 perform pg_advisory_xact_lock(hashtextextended('erase:'||req::text,0));
 select * into j from private.erasure_jobs where request_id=req for update;
 if not found then
  if step is distinct from 'inspect' then raise exception 'Unknown request'; end if;
  select d.user_id into strict u from public.account_deletion_requests d join public.users p on p.id=d.user_id
    where d.id=req and d.status='pending' and p."accountState"='deletion_requested'
      and d.uid=d.user_id::text and p.uid=d.uid for update;
  insert into private.erasure_jobs(request_id,actor,phase) values(req,u,'quarantine') returning * into j;
 end if;
 if j.phase='complete' then return '{"phase":"complete"}'; end if;
 u:=j.actor;
 if step='finish' and j.phase='auth' and not exists(select from auth.users where id=u)
    and not exists(select from public.users where id=u) and not exists(select from public.push_device_registrations where user_id=u)
 then
   update private.erasure_jobs set actor=null,completed_at=now(),phase='complete' where request_id=req;
   return '{"phase":"complete"}';
 end if;
 -- Ownership transfer, a legal hold or mixed-purpose uploads require separate review.
 if exists(select from public.churches where owner_user_id=u or "ownerUserId"=u::text)
  or exists(select from public.church_registration_requests where requested_by_user_id=u)
  or exists(select from public.reels where author_id=u::text)
  or exists(select from public.community_posts where author_id=u and (origin_church_id is not null or is_persistent))
  or exists(select from public.prayer_requests where "userId"=u::text)
 then raise exception 'Ownership or retention review required'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('bucket',bucket_id,'path',name)),'[]') into media
   from storage.objects where owner_id=u::text;
 if step='quarantined' and j.phase='quarantine' then
  delete from public.push_device_registrations where user_id=u;
  update public.users set "fcmToken"=null where id=u;
  -- Ban first and wait beyond the project's longest issued JWT before final removal.
  update private.erasure_jobs set phase='waiting',after_at=now()+interval '25 hours' where request_id=req returning * into j;
 elsif step='scrub' and j.phase='waiting' and j.after_at<=now() and media='[]'::jsonb then
  if not exists(select from public.users where id=u and "accountState"='deletion_requested') then raise exception 'State changed'; end if;
  update public.announcements set author_id=null,author_name='Former member' where author_id=u;
  update public.monthly_quiz_winners set member_id=null where member_id=u;
  update public.community_posts set author_id=null,author_name='Former member',author_photo=null,content='[deleted]',
   media_path=null,media_url=null,media_thumbnail_url=null,media_thumbnail_path=null,metadata='{}' where author_id=u;
  update public.community_comments set author_id=null,author_name='Former member',author_photo=null,content='[deleted]' where author_id=u;
  update public.notifications set actor_name='Former member',actor_id=null where actor_id=u;
  update public.direct_messages set text='[deleted]',media_url=null,media_path=null,reply_context='{}',shared_content=null
   where sender_id=u::text;
  update public.direct_conversations set last_message='[deleted]' where last_sender_id=u::text;
  delete from public.grace_room_messages where author_id=u::text;
  delete from public.grace_room_participants where user_id=u::text;
  delete from room_guard.posts where actor=u;
  delete from room_guard.aliases where actor=u;
  delete from room_guard.blocks where actor=u or subject=u;
  delete from room_guard.moderators where actor=u;
  delete from public.push_device_registrations where user_id=u;
  update private.erasure_jobs set phase='auth' where request_id=req returning * into j;
 elsif step is distinct from 'inspect' then raise exception 'Unsafe transition'; end if;
 return jsonb_build_object('phase',j.phase,'actor',u,'ready',j.after_at<=now(),'media',media);
end $$;
create function public.erase_step(req uuid,step text) returns jsonb language sql security invoker set search_path='' as $$
 select private.erase_step(req,step)
$$;
grant usage on schema private to service_role;
revoke all on function public.erase_step,private.erase_step from public,anon,authenticated;
grant execute on function public.erase_step,private.erase_step to service_role;
commit;
