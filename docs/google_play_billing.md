# Grace Connect subscriptions on Google Play

Android churches subscribe through Google Play. Churches signing in on the Grace Connect website can pay through Fygaro. Both use the same church subscription record. A church with an ongoing Play subscription manages its renewal or cancellation in Google Play.

## Play Console catalogue

Use application ID `love.graceconnect`. Each subscription uses an auto-renewing monthly base plan with ID `monthly`. Configure the storefronts where the app is distributed. The app displays the localized price returned by Google Play. Use the existing published tiers as USD reference prices.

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

Churches with more than 1,000 members receive a custom quote. The in-app flow uses the monthly base plan. On each tier, add an offer with ID
`one-month-free`, the **New customer acquisition** eligibility rule for Play
accounts that have never had a Grace Connect subscription, and one **Free trial**
phase of **1 month**. The app displays the eligible trial and the localized
renewal price before opening checkout. Ineligible users see the regular monthly
plan. Rejoining after expiry starts from the church subscription screen so the new purchase can be attributed to the correct church.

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

The app receives the purchase token from Google Play. The server re-reads the purchase from Google, matches it against the original church checkout, and acknowledges an eligible transaction after recording the entitlement. Google notifications re-read that same purchase on changes to renewal, cancellation, hold, or expiry.

## Internal test

Play Console already has version code 42 (version 2.0.0). Use version code 43
for the billing test and sign the release with the app's registered upload
keystore. Load the usual signing and Android Maps settings locally, then run:

```sh
flutter pub get
flutter build appbundle --release
```

Upload `build/app/outputs/bundle/release/app-release.aab` to the
**Grace Connect – Google Play Billing test (43)** internal-testing draft.

Add the tester to both the internal track and Play's license testers list. Use a Google Play test payment method from the Android build signed for `love.graceconnect`. Check the localized price, initial access on web and Android, restore, accelerated renewal, cancellation with time remaining, expiry, and Fygaro checkout availability after the Play subscription ends. Publish only after the first Play purchase and notification are verified for the intended church.
