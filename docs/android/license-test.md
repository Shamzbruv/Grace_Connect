# Private Google Play verification

Run only with the developer's dedicated enrolled Play license tester. The private APK uses the registered package, native Play bridge and server verifier. Its separate Flutter entry point runs only in profile mode. It is debug-signed. Never upload this APK to a Play track or give it to other users.

## Before touching checkout

1. Confirm the exact designated Gmail in Play Console → Settings → License testing. Track enrollment alone does not establish license testing. Use a physical ARM Android test phone with Google Play, an up-to-date Play Store and only this Google account. Verify the account country, existing subscriptions and trial eligibility. Never add a card. Avoid a device with an existing Grace Connect installation. Signing differs and uninstalling the normal app could erase device data.
2. Check the private APK against its companion SHA256SUMS.txt. Install that file directly on the test phone. Google documents [license testing with sideloaded apps](https://developer.android.com/google/play/billing/test). Leave the signed distribution AAB and production APK alone. Both deliberately refuse test checkout.
3. Open **Grace Connect · License lab**. Sign in with the verified Grace Connect developer login that manages Bull Bay. The Play Gmail identifies the Play account, while the app login establishes church authority. Enter no Google credentials in this app. Use only the named test phone. Do not post passwords, receipt identifiers, screenshots containing account details or tokens.
4. Expect Bull Bay, 0–50, existing church access trialing and no existing test order. Confirm continued access in the normal app and on web. If there is any order, choose **Restore test purchase** before attempting checkout. No trials shown means stop and investigate the tester, eligibility, region or connection. Do not substitute a paid offer.

## Single no-charge rehearsal

- Confirm enrollment, tick the acknowledgement and choose the monthly one-month free offer. Inspect the Google sheet. Continue only if the correct package, church plan, Gmail, free trial and Google **Test card, always approves** are explicit. Cancel for any other instrument, absent test indication, unclear terms or offer change. A zero amount today can still be a real subscription. Google controls tester identity and payment instruments. The application cannot inspect or force them.
- A cancelled sheet can leave a five-minute hold. Restore before retrying. Avoid a second checkout and do not repeat a completed purchase. If Google's free trial has already been used, stop. Play Billing Lab's trial eligibility feature may be used with the same enrolled tester. Never enable real payment methods.
- Google accelerates license periods. Keep the app open, check the response promptly and press **Refresh evidence**. If Google delays confirmation, restore. Do not assume a client success message proves acknowledgement. Check the server evidence below while the trial phase is active.
- Restore once after reopening and signing in again. Verify no second order or trial. Observe one automatic renewal before using **Manage in Google Play**. Cancel that test subscription in Play and refresh after cancellation and again after expiry. The membership dashboard should retain its pre-existing church trial through its original end throughout.
- Sign out and remove only the private app from this dedicated device when done. Keep all test evidence private. Never cancel a real subscription as part of this test.

| Gate | Pass evidence |
|---|---|
| Genuine license order | Google supplied testPurchase, matching product, offer, account and checkout. One new bound test order. |
| Acknowledgement | Google subsequently reports acknowledged. HTTP success alone is insufficient. |
| Trial | Explicit free trial phase and future expiry. Missing phase is inconclusive. |
| Restoration | Same order after restore, active test access, no second checkout. |
| Duplicate prevention | Existing purchase restored or new checkout unavailable while active. No second purchase attempt required. |
| Renewal | Later server expiry for the same order, automatic renewal on, authenticated RTDN observation. A period change without RTDN needs investigation. |
| Cancellation | Google reports cancelled with renewal off. Test access remains until the recorded expiry. |
| Expiry | Google reports expired. Test access becomes inactive and no paid entitlement appears. |
| Isolation | The mapped church and tier match. Church trial dates and renewal settings are unchanged on server, Android and web. Production settlement is covered separately with synthetic subscriptions. |

**Operator verification**. Use [read-only evidence](license-evidence.sql) before and after the test in a trusted administrative session. It returns no credentials, receipt identifiers, account details or raw purchase tokens. Never expose it as a public RPC. Record UTC times and outcomes only. A license test never replaces the real church entitlement. Full cross-client production settlement needs independent isolated QA before enabling charges.

If an order is unmatched or the wrong account appears, stop. Preserve test mode. Check authenticated notifications and Google status, then restore. Never edit church trial rows to simulate a pass. The prelaunch test gate closes automatically when the existing trial ends or church eligibility changes.
