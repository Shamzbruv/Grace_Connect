# Grace Connect subscriptions on Google Play

Android churches subscribe through Google Play. Churches signing in on the Grace Connect website can pay through Fygaro. Both use the same church subscription record. A church with an ongoing Play subscription manages its renewal or cancellation in Google Play.

## Play Console catalogue

Use application ID `love.graceconnect`. Google Play supplies the localized recurring price. Monthly USD amounts below are reference prices only. Do not derive quarterly or annual charges from them.

| Base plan | Recurring period | Active members | Plan count |
| --- | --- | --- | --- |
| `monthly` | `P1M` | 0–1,000 | 10 |
| `quarterly` | `P3M` | 0–1,000 | 10 |
| `annual` | `P1Y` | 0–300 | 5 |

Each base plan has a `one-month-free` acquisition offer with a single zero-price `P1M` phase, then the recurring price. The Android app uses the eligible offers returned for the signed-in Play account. It rechecks the selected price and offer before opening checkout. If the free offer disappears, refresh the choices and ask the tester to select again. A paid option must never silently replace a selected trial.

| Active members | Subscription product ID | Monthly USD |
| --- | --- | ---: |
| 0–50 | `grace_connect_tier_0_50` | 17 |
| 51–100 | `grace_connect_tier_51_100` | 34 |
| 101–150 | `grace_connect_tier_101_150` | 51 |
| 151–200 | `grace_connect_tier_151_200` | 68 |
| 201–300 | `grace_connect_tier_201_300` | 85 |
| 301–400 | `grace_connect_tier_301_400` | 102 |
| 401–500 | `grace_connect_tier_401_500` | 119 |
| 501–700 | `grace_connect_tier_501_700` | 136 |
| 701–900 | `grace_connect_tier_701_900` | 153 |
| 901–1,000 | `grace_connect_tier_901_1000` | 170 |

Churches with more than 1,000 members receive a custom quote. Rejoining after expiry starts from the church subscription screen so the new purchase can be attributed to the correct church.

## Server configuration

Apply the database migration before deploying `google-play-church-billing`. Enable the Android Publisher API in Google Cloud and grant a dedicated Play publisher service account the purchase-verification and acknowledgement permissions for this app. Enable Google Play real-time developer notifications. Grant Google's Play notifications publisher access to the Pub/Sub topic and use an authenticated push subscription with a separate push identity and the edge function URL as audience. Keep the publisher credential in Supabase Edge secrets.

| Edge secret | Value |
| --- | --- |
| `PLAY_PUBLISHER_SERVICE_ACCOUNT` | Dedicated Google service-account JSON |
| `PLAY_PUBSUB_AUDIENCE` | Exact JWT audience configured on the push subscription |
| `PLAY_PUBSUB_PUSH_ACCOUNT` | Email of the authenticated Pub/Sub push identity |
| `PLAY_PUBSUB_SUBSCRIPTION` | Full Pub/Sub subscription resource name |
| `PLAY_BILLING_TEST_CHURCH_ID` | Approved test church ID |
| `PLAY_BILLING_MODE` | `test` during internal verification, then `production` |

The December 2026 test deployment uses migration `20261213230840_isolate_google_play_test_checkouts`. The test church secret must match the Bull Bay NTCOG identifier pinned in the billing function and database. Only an authorized church leader may start checkout for the server-calculated tier. Test checkout permits the existing church trial, with no changes to production access. Real purchases are rejected in test mode. The production path has no trial bypass. It supports every eligible billing period and preserves the legacy monthly default.

Google Play license tests are recorded only in `private.google_play_test_checkouts`. This table is outside the live subscription, payment and reporting paths. The service matches the church, account, checkout, exact product, base plan and offer. Renewals and expiry update only the isolated record. No test grants, extends or revokes church access on Android or web. Verify test settlement in the private table and confirm the original trial on both clients. The trial alone cannot prove purchase success.

An authenticated RTDN test message in test mode runs a read-only draft catalog check. Inspect the function logs for the matching test notification and counts of plans and free offers. This does not validate a Play transaction.

The app receives the purchase token from Google Play. The server re-reads the purchase from Google, matches it against the original church checkout, and acknowledges an eligible transaction after recording the result in the appropriate billing path. Google notifications re-read that same purchase on changes to renewal, cancellation, hold, or expiry.

## December 27 production preparation

Version 7 on Supabase is still in test mode. The service-only catalogue check reads Play without requesting a purchase. The Jamaica catalogue returned three active plans and three active offers in the first tier. The other 22 plans and offers were drafts. The [USD reference](apple/play-jm-usd.json) records the Play response, including the distinct quarterly and annual amounts. Keep using the Play Billing Library for customer-facing prices.

Migrations 20261227125116 and 20261227125329 bind production checkout selection to the verified product, period and offer, and authorize read-only catalogue diagnostics. Both reject ordinary clients. The release app declines a test-mode catalogue. Do not open production until the intended plans are active and purchase acknowledgement, cancellation, expiry and shared access are confirmed with a separately authorized license test. Use an internal testing client for that test. A production switch affects already installed clients.

## Internal test

On December 19 the owner confirmed that Google Play had activated the monthly, quarterly and annual plans for `grace_connect_tier_0_50` and their one-month trial offers. Leave the other plans and offers unchanged. The deployed RTDN diagnostic counts drafts only, so its count excludes activated plans.

In 2.0.2+44, a failed or empty Play catalog could hide the entire panel during a church trial. Build 45 puts the Android panel above the account details, refreshes after resume and pull-to-refresh, and shows a retry action. The server must authorize a test checkout for an existing trial. A missing price or offer never creates a checkout button. Check membership and billing permissions, Play installation, account, country and offer eligibility if prices are unavailable. The localhost sample uses no live services for billing or policy actions.

When testing is separately authorized and eligible plans are available, use a license tester on the internal track. A Play trial alone does not guarantee a no-charge test. Cancel if Google Play does not explicitly show a test payment method. Never use a real payment method. Check the exact trial, localized renewal price and interval before starting. Verify the isolated test state, restore, renewal, cancellation, expiry, and the unchanged church trial on Android and web.

## Verification on December 13, 2026

- The original Play Console test reached Supabase at 22:56:25 UTC. Following deployment, a separate authenticated Pub/Sub test reached function version 4 at 23:11:39 UTC. The function returned HTTP 200 and its read-only Publisher API check reported 25 draft plans and 25 matching free trial offers. The deployed function rejected unsigned checkout and notification requests with HTTP 401.
- The deployed SQL rules accepted all 25 plan and trial combinations. They rejected unknown offers, weekly billing and annual plans beyond 300 members. Both service functions are restricted to the service role for API callers, and row-level security is enabled on the private table.
- The pre-deployment and post-deployment digests of all live subscription rows matched. Bull Bay had 15 active members and retained its trial through December 31, 2026. No test checkout, purchase or billing event was recorded.
- Local checks passed for the Kotlin billing bridge, targeted Dart analysis, 2 Flutter checkout tests, 26 isolated database tests and 71 shared Edge Function tests. A mocked endpoint test covered the trial bypass, wrong church, plan, offer and mode. No Play transaction, acknowledgement or device purchase was attempted.

## December 27 Android rehearsal update

Billing version 9 remains in test mode. Migration 20261227200338 adds an isolated evidence log and a single verified operator binding. The private [license test](android/license-test.md) requires a profile build, an authenticated authorised church manager, the approved church, an active non-renewing church trial, the 0–50 product and an eligible trial offer. The distribution build still refuses test checkout. The dedicated client adds x-grace-license-lab to request stricter server handling. This header grants no privileges. Existing clients retain their original checkout paths.

The service-only operator check can read the [Jamaica catalogue](android/jamaica-plans.csv) and, with checkBuild46 enabled in test mode, query generated APK availability for codes 45 and 46. It creates no Play edit. The 22 draft pairs must remain held pending approval. Use the [Android readiness report](../ANDROID_PRODUCTION_READINESS.md) for current evidence and outstanding gates.
