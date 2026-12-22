import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/screens/settings/studio_preview.dart';
import 'package:grace_connect/screens/settings/widget_studio.dart';
import 'package:grace_connect/services/daily_grace_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await DailyGraceService.catalogue();
  });
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    DailyGraceService.channel.setMethodCallHandler(null);
    messenger.setMockMethodCallHandler(DailyGraceService.channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('home, lock and wallpaper adapt across all three device families',
      (tester) async {
    final key = GlobalKey();
    final long = DailyScripture(
        'Psalm 23:1', List.filled(40, 'A long reflection.').join(' '));
    final taps = <String>[];
    for (final device in StudioDevice.values) {
      for (final mode in [0, 1, 2]) {
        for (final kind in [0, 1, if (mode != 2) 2]) {
          final ratio = device == StudioDevice.ipad ? .75 : .45;
          await tester.pumpWidget(MaterialApp(
              home: Scaffold(
                  body: Center(
                      child: SizedBox(
                          width: 260,
                          child: StudioPreview(
                            device: device,
                            mode: mode,
                            kind: kind,
                            skin: device.index,
                            scale: 1.25,
                            position: .8,
                            verse: kind == 2 ? null : long,
                            photo: null,
                            canvasKey: key,
                            ratio: ratio,
                            onShortcut: taps.add,
                          ))))));
          await tester.pump();
          expect(tester.takeException(), isNull);
          if (kind == 2) {
            for (final action in studioShortcuts) {
              await tester.tap(find.text(action.$1));
              expect(taps.last, action.$1);
            }
          }
          if (mode == 2) {
            final boundary = key.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
            expect(boundary.size.aspectRatio, closeTo(ratio, .0001));
            expect(find.text('9:41'), findsNothing);
            expect(find.text(long.text), findsOneWidget);
          }
        }
      }
    }
    expect(taps.length, 18);
  });

  testWidgets(
      'style and pin update the studio preferences without touching existing app data',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'studio.skin': 1, 'studio.scale': 1.2, 'sentinel': 'keep'});
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(DailyGraceService.channel, (call) async {
      calls.add(call);
      if (call.method == 'pinShortcuts') {
        throw PlatformException(code: 'unsupported');
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: WidgetStudioScreen()));
    await tester.tap(find.text('Shortcuts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orbit'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add to Home Screen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to Home Screen'));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), ['style', 'pinShortcuts']);
    expect(calls.first.arguments, {'skin': 2, 'scale': 1.2});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('sentinel'), 'keep');
    expect(prefs.getInt('studio.skin'), 2);
    expect(prefs.getDouble('studio.scale'), 1.2);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets(
      'Android and iOS deliver only approved cold and warm shortcut destinations',
      (tester) async {
    const codec = StandardMethodCodec();
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      final navigator = GlobalKey<NavigatorState>();
      messenger.setMockMethodCallHandler(DailyGraceService.channel,
          (call) async {
        if (call.method == 'configureQuoteWidget') {
          throw PlatformException(code: 'missingGroup');
        }
        return {'destination': 'shortcuts'};
      });
      await tester.pumpWidget(
          MaterialApp(navigatorKey: navigator, home: const SizedBox(), routes: {
        '/widget-shortcuts': (_) => const WidgetShortcutsScreen(),
        for (final action in studioShortcuts)
          action.$3: (_) => Text('Opened ${action.$1}')
      }));
      await DailyGraceService.initialize(navigator,
          quoteApiUrl: 'https://invalid.example', quoteApiKey: 'sample');
      await tester.pumpAndSettle();
      expect(find.text('Grace shortcuts'), findsOneWidget);
      await tester.tap(find.text('Bible'));
      await tester.pumpAndSettle();
      expect(find.text('Opened Bible'), findsOneWidget);
      for (final action in studioShortcuts) {
        await messenger.handlePlatformMessage(
            'love.graceconnect/home_widget',
            codec.encodeMethodCall(
                MethodCall('open', {'destination': action.$1.toLowerCase()})),
            (_) {});
        await tester.pumpAndSettle();
        expect(find.text('Opened ${action.$1}'), findsOneWidget);
      }
      await messenger.handlePlatformMessage(
          'love.graceconnect/home_widget',
          codec.encodeMethodCall(
              const MethodCall('open', {'destination': '/developer'})),
          (_) {});
      await tester.pumpAndSettle();
      expect(find.text('Opened Events'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
      'compact and tablet layouts support large accessibility text and lock wallpaper cancellation',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <String>[];
    messenger.setMockMethodCallHandler(DailyGraceService.channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    for (final size in [
      const Size(320, 640),
      const Size(768, 1024),
      const Size(1024, 768)
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: MediaQueryData(
                  size: size, textScaler: const TextScaler.linear(1.6)),
              child: const WidgetStudioScreen())));
      // The cached catalogue was loaded outside the fake frame clock.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.byType(StudioPreview), findsOneWidget);
      await tester.tap(find.text('Wallpaper'));
      await tester.pumpAndSettle();
      final button = find.text('Set Lock Screen wallpaper');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(calls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
