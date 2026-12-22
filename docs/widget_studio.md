# Widget Studio · 2.0.4 (46)

## Local review

The review entry point opens Widget Studio with a bundled verse and a sample
Daily Word. Select Android, iPhone or iPad, switch between Home, Lock and
Wallpaper, and try a palette or shortcut. Use the back button for the
dashboard and the widget icon in the toolbar to return. Add `?studio=0` to
open the dashboard first. The review app does not initialize Firebase,
Supabase or Play Billing. Shortcut taps explain their destination. Native
pinning and wallpaper replacement are unavailable in review mode.

To build the preview from source, run the following command from the app directory.

```sh
flutter build web --release --target=lib/preview_main.dart \
  --dart-define=GRACE_PREVIEW=true --no-web-resources-cdn --pwa-strategy=none
```

Serve only the screened preview assets on loopback. Keep service credentials,
platform configuration files and the repository outside the web root.

The [Outfit fonts](https://github.com/google/fonts/blob/main/ofl/outfit/OFL.txt)
ship with their license in assets. The preview uses bundled type for the
device interface and as a fallback when the host has no serif font.

## Integration and upgrade checks

- Install over the previous version using the same app identity, signing
  certificate and distribution channel. Do not uninstall or clear storage.
  Check the existing login, church, tutorial state, theme, subscription and
  trial dates before and after the upgrade. Never use a purchase to verify this.
- Android keeps the existing DailyGraceWidget and DailyWordWidget receiver
  classes. GraceShortcuts is additive. Test existing placements, pin requests,
  the manual widget picker, drag resizing, rotation, reboot, offline use,
  midnight rollover and recovery after a network interruption.
- Try Samsung One UI, Pixel Launcher, Xiaomi HyperOS, Motorola and OnePlus
  OxygenOS. Also test a third-party launcher and an older supported device.
  Include large font and display sizes, narrow grids, battery saver and a
  launcher that declines a pin request. Check every tap from a stopped and
  running app. Verify protected destinations remain gated after logout.
- [Android lock screen support](https://android-developers.googleblog.com/2025/03/widgets-on-lock-screen-faq.html)
  depends on the host. Where available, check the keyguard layout and unlock
  flow. Where absent, try exporting a PNG. The Android replacement action
  requires confirmation and targets only the lock wallpaper. Verify cancellation
  leaves both wallpapers intact. Never place private content on a shared screen.
- For iPhone and iPad, check the registered Runner bundle identifier, the
  matching identifier with suffix `.GraceWidgets`, and the same
  `group.<Runner bundle identifier>.widgets` container in **both** profiles.
  Check embedded extension signing and the host's existing push configuration.
  Verify the gallery, [WidgetKit families](https://developer.apple.com/documentation/widgetkit/supporting-additional-widget-sizes),
  system tinting, Lock Screen accessory widgets where supported, and iPad's
  extra-large reading widget. Test the share popover after scrolling and rotation.
- Check Daily Grace against the local date and Daily Word against the public
  message. Verify a quote opens its own record, and Bible, Quiz and Events
  open the right screen. Apple’s compact shortcut accessory opens a selector.
  Confirm widgets reload after saving a style. Check the exported PNG contains
  only the selected background and reading, without the device frame or clock.

The illustrated preview is a layout guide. Launcher padding, tint, accessory
availability, background refresh and signed upgrades require real devices.
