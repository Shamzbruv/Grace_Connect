import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/main.dart';
import 'package:grace_connect/providers/theme_provider.dart';
import 'package:grace_connect/providers/user_role_provider.dart';
import 'package:grace_connect/screens/splash_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Startup leads to sign-in on a compact phone', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    const play = MethodChannel('de.ffuf.in_app_update/methods');
    final messenger = tester.binding.defaultBinaryMessenger;
    var checks = 0;
    messenger.setMockMethodCallHandler(play, (call) async {
      expect(call.method, 'checkForUpdate');
      if (++checks == 1) throw PlatformException(code: 'offline');
      return {
        'updateAvailability': 1,
        'flexibleAllowed': false,
        'immediateAllowed': false,
        'installStatus': 0,
        'updatePriority': 0,
        'packageName': 'love.graceconnect',
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(play, null));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => UserRoleProvider()),
        ],
        child: const MyApp(),
      ),
    );

    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('Grace Connect'), findsOneWidget);
    expect(checks, 1);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(checks, 2);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Create an account'), findsOneWidget);

    final password = find.byType(TextField).last;
    expect(tester.widget<TextField>(password).obscureText, isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(password).obscureText, isFalse);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
