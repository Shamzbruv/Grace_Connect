# Grace Connect update and policy notifications

## Integrate into the current release source

The parent of this change is 2.0.1+43. Apply only this commit to the current working release on a clean integration branch. Preserve the newer billing implementation, the current version number, signing configuration and all existing local work. Resolve any conflicts in main.dart or the notification service by keeping both features. The Supabase migration and function have already been applied. Do not deploy the rest of the older backend.

Run flutter pub get, format the changed Dart files, run flutter analyze and flutter test, and review the dependency lockfile. Test an upgrade between two internal Play builds. Confirm the Play prompt on launch and resume, a single local reminder per available version, dismiss and retry, permission denied, app restart and a fully updated phone. The app cannot turn on auto-update for the owner. A remote reminder is a separate, developer-triggered operation.

## Developer portal

Sign in as a super developer, then open Updates & policies. Check the registered device count after signing into an updated handset with notifications enabled. Allow time for registration. Wait for clients supporting both new routes before using broadcasts. Test with synthetic accounts on a staging project first. Never use a live policy announcement as a smoke test.

For an Android release, confirm general availability before entering its version name, integer build number and short description. The dashboard targets enabled Android registrations whose last recorded build is strictly lower. Unknown build numbers are excluded. While registrations are stale, the actual Play Store availability check on the device takes precedence.

For a policy, publish the page and update the active policy_documents version together through the existing policy process. Every content change requires a new version. Review the linked page and summary before confirming. The dashboard sends once per document version to current accounts and separately attempts delivery to registered devices. It does not create or edit legal documents. Firebase acceptance does not guarantee delivery. Retry pending records after checking the dashboard. Opening a notification only marks the inbox item read. The explicit read button records a separate per-account timestamp. Earlier versions become archived when superseded. This never writes consent records.

## Billing check

Use the Play-installed build and a Jamaican license tester. For Bull Bay NTCOG inspect the catalog result for testMode, trialBypass, basePlanIds and grace_connect_tier_0_50. Check that the Flutter panel handles all three plans and shows a retry state when a test catalog fails. Preserve the manual grant. Stop if checkout displays a real payment method. Production currently supports only monthly without offers. Validate production plan and offer support separately before any production change.
