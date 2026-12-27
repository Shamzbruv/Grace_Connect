-- Read only. Use an authorised project operator session. Returns no purchase tokens.
begin read only;
set local request.jwt.claim.role = 'service_role';
select public.play_lab_status(actor) - 'churchId' as rehearsal,
       public.get_web_subscription_portal_context_internal(actor) #>> '{subscription,currentPeriodEnd}' as original_period_end,
       public.get_web_subscription_portal_context_internal(actor) #>> '{subscription,autoRenews}' as church_renews
from private.launch_operator;

select count(*) filter (where token_hash is not null) as bound_orders,
       count(*) filter (where token_hash is null and created_at > now()-interval '5 minutes') as recent_starts
from private.google_play_test_checkouts c join private.launch_operator o on o.actor=c.requested_by;

select dense_rank() over(order by c.created_at,c.id) as order_number,
       c.tier_code,c.base_plan,c.offer_id,e.observed,e.source,e.google_state,
       e.state,e.acknowledged,e.trial_phase,e.renews,e.expires_at
from private.play_license_events e
join private.google_play_test_checkouts c on c.id=e.checkout
join private.launch_operator o on o.actor=c.requested_by
order by e.observed desc limit 50;
rollback;
