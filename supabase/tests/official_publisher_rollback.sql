-- Run only in an isolated test project with a super developer and no existing official posts.
begin;
select set_config('request.jwt.claim.sub',(select user_id::text from public.developer_accounts where developer_role='super_developer' and status='active' limit 1),true);
do $$ declare item uuid; dest text; begin
foreach dest in array array['feed','both','reels'] loop
 item:=public.gc_publish_official(auth.uid(),gen_random_uuid(),gen_random_uuid(),dest,'test','other',5100,10500,0.5625,true);
 if (exists(select from public.get_community_feed() where id=item))<>(dest<>'reels') or public.can_read_reel(item)<>(dest<>'feed') then raise exception 'visibility failure'; end if;
 if dest<>'feed' and not exists(select 1 from jsonb_array_elements(public.get_reel_grace_feed()->'reels') x where x->>'id'=item::text and x->>'author_name'='Grace Connect') then raise exception 'reel missing';end if;
 perform public.gc_studio(item);
 if exists(select from public.get_community_feed() where id=item) or public.can_read_reel(item) then raise exception 'archive failure'; end if;
end loop;
end $$;
select display_name,visibility,accepts_messages,jsonb_array_length(public.gc_studio()->'items') as tests,has_function_privilege('authenticated','public.gc_publish_official(uuid,uuid,uuid,text,text,text,int,bigint,numeric,boolean)','execute') direct_write from social_profiles where user_id='a5d72a94-8123-45fd-a13d-162052ae16ba';
rollback;
