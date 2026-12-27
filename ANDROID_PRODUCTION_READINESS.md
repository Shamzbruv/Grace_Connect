# Grace Connect Android 2.0.4+46 · January 1, 2027 launch review

**NO-GO for production** as of December 27, 2026. The signed upload candidate passed local verification. A genuine license test, catalogue activation, a coordinated Grace Rooms transition, device testing, policy confirmation and final approval remain open. Apple activation is independent.

## Which file to use

| File in the local 2.0.4+46 release folder | Purpose | SHA-256 |
|---|---|---|
| grace-connect-2.0.4+46.aab | Signed Google Play candidate. Hold for approval. | 06e7ed4d9fa1d4f9790bd36fb23282b4b93ad46784153af8d8e641b53a77d94a |
| grace-connect-2.0.4+46.apk | Signed distribution behaviour for direct installation | a53a6347f243a3fdca620d7d54950cef7a96b24c9e26b1cf0cdd462a36159464 |
| internal/Grace-Connect-LICENSE-ONLY-46.apk | Private, debug-signed ARM profile for a separate test phone. Never upload. | 8230405ccd6b80b1c4f6aaa7aa1ac41d010d78b1a5169c9ec3d050963c6ec517 |

The signed candidate uses [3f3fe29c8c41aad866792ae8ede7883cdce3726a](https://github.com/Shamzbruv/Grace_Connect/commit/3f3fe29c8c41aad866792ae8ede7883cdce3726a) from the Apple preparation history. The original release branch at f501878 is an earlier snapshot. [Source check](tool/android/check_release.py) compared every one of 461 recorded signing input files to fetched GitHub blobs in lib, android, packages, third_party, assets and both pubspec files. None changed in Android preparation. The preserved AAB hash matches. All three AOT architectures contain the expected billing and room calls and exclude the license entry point. This verifies the recorded inputs and artifact chain. It does not establish a reproducible rebuild of SDKs, generated files, private configuration or keys outside Git.

Bundletool validation, AAB signature verification, APK verification, 16 KB ZIP alignment and the six 64-bit native library checks passed. Both upload certificates match build 45. SHA-256 of the local certificate is 570bf10cb5beb435cd1faf75cc17737875fd9e30f1d43169d92477a04062f3b2. Play App Signing can use a different installed certificate. Package love.graceconnect, version 2.0.4 code 46, min SDK 26, target 36, non-debuggable, ARMv7/ARM64/x86-64, Billing 8.3.0, Maps configuration, Daily Grace and Daily Word widget receivers verified.

**No rebuild is required by these changes.** The new client has a separate profile entry point outside the production app. On December 27 the existing Publisher service returned HTTP 200 and generated APKs for 45, HTTP 404 for 46 via [generatedapks.list](https://developers.google.com/android-publisher/api-ref/rest/v3/generatedapks/list). No edit or upload was made. Check pending drafts, higher codes and App bundle explorer before upload. Use the same artifact if already accepted. A new binary after an upload needs the next unused higher code, at least 47 if 46 is consumed.

## Server and portal

- The verified active super developer who manages the approved test church is pinned by Auth and developer IDs in a restricted table. The Play tester login is separate. The staged migration checks this binding before granting the first moderator role. No live room grant or forced client transition occurred.
- [Developer desk at 37c34b9](https://github.com/Shamzbruv/Grace_Connect_Landing/commit/37c34b9faae7413056e11552144cdf38e935571f) adds report and pending review, approval, rejection, message removal, suspension, reinstatement, audit, appointments and revocation. The [room SQL](supabase/staging/moderated_rooms.sql) denies self-review, limits appointments to the owner and verified existing staff, checks account status on every call and denies legacy raw access at cutover. Only the last 200 decisions appear in the UI. The audit table retains the history.
- The live preflight found ten expected open platform rooms, one verified owner, one legacy realtime publication entry and no authenticated public view reading raw message or participant tables. The moderated RPC remains absent. The signed app expects this RPC for messaging. Use the [coordinated transition plan](docs/android/cutover.md) before rolling out build 46. The staged website also corrects conflicting renewal language and explains room privacy.
- Supabase billing migration 20261227200338 and function version 9 are live in test mode. The deployed handler and both shared imports match local source. The endpoint rejected unauthenticated status with 401 and anonymous operator access with 403. Ordinary authenticated and anonymous callers lack direct execution rights on the lab helpers. No IAM, Play catalogue or billing-mode change.
- The [Jamaica worksheet](docs/android/jamaica-plans.csv) compares all 25 prices to the prior committed USD schedule using decimal arithmetic. Ten monthly, ten quarterly and five annual up to 300 members match. Each offer has one free P1M acquisition phase. Only tier 0–50 is active at USD 16.99 monthly, USD 48 quarterly and USD 180 annually. The other 22 pairs are drafts. The worksheet is a review list, not an import or activation command.

## Verification and remaining evidence

**486 automated tests passed**, plus the isolated portal browser scenario. Flutter analysis and the separate billing bridge test analysis passed. The private APK compiled for ARMv7 and ARM64. Its debug certificate differs from the upload certificate. Both architectures contain the restricted status route, offer and tester checks.

| Suite | Passed | Evidence boundary |
|---|---:|---|
| Flutter | 299 | Full suite including new eligibility tests |
| Flutter billing bridge | 3 | Monthly, quarterly and annual method-channel and HTTP doubles, restore and duplicate prevention |
| Supabase database and handler harness | 34 | Isolated PostgreSQL fixtures and mocked handlers, including moderator roster and denial cases |
| Shared Deno functions | 75 | Shared rules and catalogue. Deployed billing function type-check passed. |
| Node | 22 | Acknowledgement and retention tests |
| Android native | 9 | Reran existing compiled JUnit widget, date and attendance tests |
| Developer and public website | 44 | Static and behavioural coverage including updated disclosures |

The separate headless browser scenario rendered hostile text without interpretation, exercised moderation and owner actions and cleared the desk on access denial and logout using a synthetic RPC. No physical device or live user session was involved.

Google verification still shows zero bound license orders and zero rehearsal events. The approved church remains trialing with automatic renewal off. Complete the [private license test](docs/android/license-test.md) before the existing trial expires. The app cannot verify a Play email or force a test card. Use only the designated license tester and stop if Google displays any live payment instrument. Track membership alone is insufficient.

| Required evidence | Current result |
|---|---|
| Free trial and acknowledgement | Simulated Google responses passed, including an unconfirmed acknowledgement. A real license trial and independent Google acknowledgement are pending. |
| Restore and duplicate prevention | Synthetic replay, authorisation, existing-order and checkout locks tested. Same-token device restore still pending. |
| Renewal, cancellation, expiration | Synthetic state transitions passed. Await accelerated renewal, cancellation and expiry via authenticated Play notifications. |
| Entitlement and trial safety | Test data stays in a separate ledger. Simulated church settlement and preservation tests passed. Real licence evidence and isolated multi-client verification remain required. |

Use [release notes](docs/android/release-notes.txt), [listing](docs/android/store-listing.md), [Data safety worksheet](docs/android/data-safety.md), [operator evidence](docs/android/license-evidence.sql) and [launch gates](docs/android/cutover.md). Public privacy, deletion, support and community links returned HTTP 200. No production publication, draft activation, real purchase, notification campaign or emulator launch was performed.
