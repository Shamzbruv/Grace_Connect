import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/screens/settings/bible_settings_screen.dart';
import 'package:grace_connect/screens/settings/studio_preview.dart';
import 'package:grace_connect/screens/settings/widget_studio.dart';
import 'package:grace_connect/services/daily_grace_service.dart';
import 'package:grace_connect/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await DailyGraceService.catalogue();
  });

  for (final device in [
    ('compact phone', const Size(375, 667), 2.0, 20.0, 0.0),
    ('large phone', const Size(440, 956), 1.0, 62.0, 34.0),
    ('tablet', const Size(1032, 1376), 1.0, 24.0, 20.0),
  ]) {
    for (final studio in [true, false]) {
      testWidgets('${device.$1} ${studio ? 'Widget Studio' : 'Bible & Study'}',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = device.$2;
        final safe = EdgeInsets.only(top: device.$4, bottom: device.$5);
        await tester.pumpWidget(MaterialApp(
          theme: studio ? AppTheme.lightTheme : AppTheme.darkTheme,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  padding: safe,
                  viewPadding: safe,
                  textScaler: TextScaler.linear(device.$3)),
              child: child!),
          home:
              studio ? const WidgetStudioScreen() : const BibleSettingsScreen(),
        ));
        // The cached reading future originates outside the test's frame clock.
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        await tester.pumpAndSettle();
        final title = find.text(studio ? 'Widget Studio' : 'Bible & Study');
        expect(tester.getTopLeft(title).dy, greaterThanOrEqualTo(device.$4));
        if (studio) {
          expect(find.byType(StudioPreview), findsOneWidget);
          expect(find.textContaining('launcher'), findsNothing);
          expect(find.textContaining('Tap Add Widget'), findsOneWidget);
          await tester.tap(find.text('Lock'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Lock Screen content'), findsOneWidget);
        } else {
          expect(find.byType(Slider), findsOneWidget);
          expect(find.text('Show Verse Numbers'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    }
  }
}
