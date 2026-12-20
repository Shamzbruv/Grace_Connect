-- Official publisher has no login, credentials, church affiliation or developer privileges.
insert into auth.users(id,instance_id,aud,role,email,banned_until,created_at,updated_at,raw_app_meta_data,raw_user_meta_data)
values('a5d72a94-8123-45fd-a13d-162052ae16ba','00000000-0000-0000-0000-000000000000','authenticated','authenticated',
'official-publisher@graceconnect.invalid','9999-12-31 00:00:00+00',now(),now(),'{"gc_official":true}',
'{"fullName":"Grace Connect","avatar_url":"https://graceconnect.love/assets/brand-mark.png","bio":"Official updates from the Grace Connect team."}');
update public.users set "displayName"='Grace Connect',"allowMessages"=false,"allowFamilyLinkRequests"=false,
"showContactInfo"=false,"isProfilePrivate"=false where id='a5d72a94-8123-45fd-a13d-162052ae16ba';
update public.social_profiles set accepts_messages=false,searchable=true,metadata=coalesce(metadata,'{}')||'{"official":true}'::jsonb
where user_id='a5d72a94-8123-45fd-a13d-162052ae16ba';
create table private.gc_publications (
 id uuid primary key, request_id uuid unique not null, editor uuid not null, destination text not null check(destination in ('both','feed','reels')),
 caption text not null, created_at timestamptz not null default now(), archived_at timestamptz, archived_by uuid
);
alter table private.gc_publications enable row level security;
revoke all on private.gc_publications from public,anon,authenticated;

create function public.gc_studio(p_archive uuid default null) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_admin public.developer_accounts;
begin
 select * into v_admin from public.require_developer(array['super_developer']);
 if v_admin.user_id is distinct from auth.uid() then raise exception 'Developer account mismatch'; end if;
 if p_archive is not null then
  update private.gc_publications set archived_at=now(),archived_by=auth.uid() where id=p_archive and archived_at is null;
  if not found then raise exception 'Publication unavailable'; end if;
  update public.reels set status='hidden',updated_at=now() where id=p_archive and author_id='a5d72a94-8123-45fd-a13d-162052ae16ba' and status='ready';
  update public.community_posts set expires_at=now() where id=p_archive and author_id='a5d72a94-8123-45fd-a13d-162052ae16ba';
 end if;
 return jsonb_build_object('editor',auth.uid(),'items',coalesce((select jsonb_agg(t order by created_at desc) from (
 select id,request_id,caption,destination,created_at,archived_at from private.gc_publications order by created_at desc limit 100) t),'[]'));
end $$;
revoke execute on function public.gc_studio(uuid) from public,anon;
grant execute on function public.gc_studio(uuid) to authenticated;

create function public.gc_publish_official(p_editor uuid,p_id uuid,p_request uuid,p_target text,p_caption text,p_category text,p_duration int,p_size bigint,p_ratio numeric,p_comments boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare
 author constant uuid := 'a5d72a94-8123-45fd-a13d-162052ae16ba';
 avatar constant text := 'https://graceconnect.love/assets/brand-mark.png';
 prefix text := 'reels/'||author||'/'||p_id||'/';
 media text := author||'/official/'||p_id||'/';
 base constant text := 'https://nimgsgnkcvddomrgkawb.supabase.co/storage/v1/object/public/community_media/';
begin
 if not exists(select 1 from public.developer_accounts where user_id=p_editor and status='active' and developer_role='super_developer') then raise exception 'Not permitted'; end if;
 if p_target not in ('feed','reels','both') or length(p_caption)>2200 or p_size not between 1 and 26214400 or p_duration not between 500 and 60000 or p_ratio not between 0.1 and 10 then raise exception 'Invalid media'; end if;
 perform pg_advisory_xact_lock(hashtext('grace-official-publisher'));
 if p_target<>'feed' and (select count(*) from private.gc_publications where destination<>'feed' and created_at>now()-interval '24 hours')>=10 then raise exception 'Daily reel limit reached'; end if;
 insert into private.gc_publications(id,request_id,editor,destination,caption) values(p_id,p_request,p_editor,p_target,p_caption);
 if p_target<>'feed' then
  insert into public.reels(id,author_id,caption,category,visibility,status,moderation_status,video_object_key,poster_object_key,mime_type,duration_ms,file_size_bytes,aspect_ratio,comments_enabled,published_at)
  values(p_id,author::text,p_caption,p_category,'public','ready','approved',prefix||'video.mp4',prefix||'poster.webp','video/mp4',p_duration,p_size,p_ratio,p_comments,now());
 end if;
 if p_target<>'reels' then
  insert into public.community_posts(id,author_id,author_name,author_photo,content,media_type,media_path,media_url,media_thumbnail_path,media_thumbnail_url,media_aspect_ratio,media_fit,scope,post_type,visible_to_all_churches,metadata)
  values(p_id,author,'Grace Connect',avatar,p_caption,'video',media||'video.mp4',base||media||'video.mp4',media||'poster.webp',base||media||'poster.webp',p_ratio,'contain','global','social_post',true,jsonb_build_object('official',true));
 end if;
 return p_id;
end $$;
revoke execute on function public.gc_publish_official(uuid,uuid,uuid,text,text,text,int,bigint,numeric,boolean) from public,anon,authenticated;
grant execute on function public.gc_publish_official(uuid,uuid,uuid,text,text,text,int,bigint,numeric,boolean) to service_role;