-- Let PostgREST verify the incoming operator JWT. No writes or customer data.
create function public.play_catalog_operator() returns boolean
language sql stable security invoker set search_path='' as $$
 select auth.role() = 'service_role'
$$;
revoke all on function public.play_catalog_operator() from public, anon, authenticated;
grant execute on function public.play_catalog_operator() to service_role;
