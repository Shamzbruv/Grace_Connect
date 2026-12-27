# Grace Connect · App Store Connect worksheet

English (US) draft for 2.0.4. Confirm availability of the name, developer display name, content rights, distribution countries and actual legal owner. Use manual release. Do not select Kids or advertise paid services.

| Field | Proposed value |
|---|---|
| Name | Grace Connect |
| Subtitle | Church life, Bible and prayer |
| Primary / secondary | Lifestyle / Social Networking |
| Keywords | faith,scripture,devotional,fellowship,events,worship,quiz,attendance,community,ministry,sermon |
| Promotional text | Start with today’s Scripture, see what’s happening at church and carry a favourite verse onto your Home Screen with Widget Studio. |
| Marketing | [Grace Connect](https://www.graceconnect.love/) |
| Support | [Support policy and contact](https://www.graceconnect.love/support-policy.html) |
| Privacy | [Privacy policy](https://www.graceconnect.love/privacy.html) |
| Additional help | [Delete an account](https://www.graceconnect.love/account-deletion.html) · [Community guidelines](https://www.graceconnect.love/community-guidelines.html) |

All five URLs returned HTTP 200 during preparation. Check that the published contact link works from Safari with content blockers, that someone responds to it, and that all policies describe the iOS build before review.

## Description

Stay connected to your church throughout the week. Grace Connect brings Bible reading, prayer, church conversations and upcoming events together on iPhone and iPad.

**Make time for Scripture**

Read a Bible passage, adjust your reading settings and try a Bible quiz. Find Daily Grace and Daily Word in Widget Studio. Choose a look for your widgets, create a wallpaper or jump back into the app from a shortcut.

**Keep up with your community**

Read church announcements, watch short videos, share encouragement and follow upcoming events. Choose which notifications you want. Use the reporting and blocking tools when you need help with a conversation.

**Serve with your team**

Church leaders can coordinate events, review attendance and manage member information according to their assigned permissions. Members can choose whether to use location for supported attendance features.

Some features require an account, a connected church or an assigned role. Grace Connect is for adults. It does not provide emergency or professional medical services.

## What’s new

Widget Studio brings Scripture, Daily Word and shortcuts to iPhone and iPad. This version also improves tutorials, account notices, policy acknowledgements and controls for reporting and blocking in Grace Rooms.

For a first App Store listing, use the description and keep this text for release communications. Check character limits in [App Store version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/).

## Age rating and content rights

- Declare user-generated content and messaging/chat, including video, comments, private messages and moderated rooms. Disclose aliases. No advertising, paid random items, simulated gambling or gambling features identified. A Bible knowledge quiz has no stakes. Check prizes before answering the contests question.
- The published policy limits account use to 18+. Select the appropriate higher age override if Apple's result is lower. Do not claim verified age assurance, parental controls or child-directed design without implementation. Review [Apple’s questionnaire definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/).
- Check actual frequency of violence, weapons, death, fear, mature themes, sexual references, substance references and profanity in the licensed Scripture translation, teaching videos, counselling and user content. Do not answer “none” across the board. Declare wellness or medical topics if offered. Pastoral help must stay distinct from clinical treatment.
- Confirm external links are constrained or leave the app. Check unrestricted web access and any AI-generated content against the final feature set. Verify rights for Bible text, fonts, artwork, sound, sermons and videos, and an operating copyright complaint process.

## App privacy worksheet

Reconcile with the signed archive’s aggregated privacy report, actual SDK settings and production retention before completing [App Privacy](https://developer.apple.com/app-store/app-privacy-details/). Treat records as linked wherever an account, church, installation or persistent pseudonym can reconnect them.

| Category | Use and disclosure to verify |
|---|---|
| Name, email, phone, user ID | Account access, profiles, church administration, support and security. Include optional contact fields. |
| Sensitive info, other user content | Religious affiliation, membership, prayer requests and pastoral conversations. Check health information and contact details of third parties separately. |
| Messages, photos, videos, audio | Posts, reactions, DMs, voice notes, profile images, reports and uploaded media. Check attachments, filenames and EXIF retention. |
| Precise location | Voluntary attendance and service boundaries. Document whether coordinates leave the device, when they are discarded and what attendance records persist. |
| Device ID, product interaction | FCM registration, notification preferences, acknowledgements, feature usage and diagnostics. Review Firebase Analytics, analytics RPCs, map SDK and any coarse location derived from IP. |
| Purchases | Existing account access and subscription history. No iOS checkout or collection of card information in this build. |
| Crash, performance and other diagnostics | Service reliability, SDK errors and troubleshooting. Verify identifier linkage and symbolication. |
| Other categories requiring inspection | Search queries, financial or donation records, health details in structured forms, pastoral support and dates of birth, files, address and support tickets. Check first-party server logs and all processors. |

No cross-company ad tracking is proposed. Do not assert that the app collects no data. Verify provider practices before confirming tracking answers. Avoid religious profiles in analytics, never put ministry rosters in screenshots, and disclose any third-party AI sharing with opt-in before transmitting personal information. [Review Guidelines §5](https://developer.apple.com/app-store/review/guidelines/).

## Export, accessibility and artwork

- Inventory platform TLS, Keychain, authentication, local encryption, bundled networking and third-party cryptographic libraries. Have the owner complete [Apple’s encryption questionnaire](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) for the exact binary and territories. No exemption flag was guessed. Retain any required declaration or approval reference outside source control.
- Provide accurate [accessibility labels](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/overview-of-accessibility-nutrition-labels/) only after testing all common tasks. Check VoiceOver focus, descriptions for controls and video, contrast, Dynamic Type up to 200%, Reduce Motion, dark mode, Voice Control, captions and audio alternatives. No blanket accessibility claims.
- The host's [AppIcon set](../../ios/Runner/Assets.xcassets/AppIcon.appiconset) includes the opaque 1024 × 1024 marketing PNG. Check the compiled rendition, edge cropping, light, dark and tinted rendering on recent systems. Use the shipped artwork and confirm rights.

## Screens and optional preview

Provide 1–10 real screenshots per required display class. Use 1290 × 2796 or 1320 × 2868 for large iPhone and 2048 × 2732 or 2064 × 2752 for large iPad, portrait, or reverse dimensions for landscape. Confirm slots against [Apple’s screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/). Use opaque PNG or JPEG, no debug labels, preview controls or real user information. Inspect both families separately. Capture the genuine Widget Studio and reading settings screens, then add a synthetic dashboard, Scripture, events and an administrator workflow using the signed app. Show actual Home and Lock Screen widgets only after provisioning.

For optional footage use real in-app screen recordings, 15–30 seconds, up to 30 fps, at most 500 MB each, H.264 or ProRes 422 HQ, up to three previews per supported size and language. Portrait targets include 886 × 1920 for large iPhone and 1200 × 1600 for large iPad. Check [preview specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/). Use a silent walkthrough with a legible poster frame. Do not present localhost frames as Apple captures.

## Dedicated reviewer setup

1. Create an isolated synthetic tenant named Harbour Light Fellowship, with separate adult member and church administrator logins. Use controlled mailboxes, no personal details, no live billing, no real recipients, no platform-wide privileges. Use placeholder initials, a licensed demo clip, a dated event, non-sensitive announcements and fictional attendance. Keep credentials in a password manager and App Store Connect’s private review fields only.
2. Exercise normal authentication from a fresh install with no developer session. Provide reliable login without staff intervention using the ordinary supported authentication flow. Verify authorization at both query and UI levels. Test global feed, Rooms, search, messages, storage, notifications and cross-tenant links for isolation. A fresh church alone does not isolate global content. Do not offer access until those checks pass.
3. Keep the service and demo data available for review. Do not conceal features, pre-acknowledge new policies, bypass moderation or use a different binary for review. Arrange an approved demonstration of restricted publisher workflows without enabling broadcasts. Supply real review contact name, phone, email and details of any special access through private fields only.

## Review notes draft

Grace Connect serves adult church members and authorized administrators. Sign in with the supplied member account. Open Bible and Events, then Settings to review notifications, Widget Studio, reading preferences and account deletion. Use the second login for church administration and existing access status. Location is optional for attendance. You can decline it and continue to other areas.

Grace Rooms offers moderated prayer and encouragement in ten fixed topics. Verified members receive a persistent alias for each topic. Posts wait for a reviewer before other members can read them. Use the menu on another participant’s post to report it or block the author. The moderation queue supports removal and suspension. The server keeps the account association private for investigation. There is no random matching. Contact support@graceconnect.app for safety concerns. The app also includes public posts, video and private messages.

The iOS client reads existing church entitlements. It does not start checkout or direct users to another store. Explain who buys access, what features require it, whether individuals can buy access elsewhere and why the selected model fits the service. Attach any prior Apple correspondence. Remove the editing instructions from these notes only once those facts are confirmed.
