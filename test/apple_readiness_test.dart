import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/models/church_subscription_management.dart';
import 'package:grace_connect/services/apple_private_storage.dart';
import 'package:grace_connect/services/room_safety.dart';
import 'package:grace_connect/screens/subscription/apple_access.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Apple catalogue matches all 25 church periods without enterprise sales',
      () {
    final periods = ChurchSubscriptionTier.all.expand(applePeriods).toList();
    expect(periods.where((p) => p == 'monthly'), hasLength(10));
    expect(periods.where((p) => p == 'quarterly'), hasLength(10));
    expect(periods.where((p) => p == 'annual'), hasLength(5));
    for (final count in [300, 301, 1000, 1001]) {
      final choices =
          applePeriods(ChurchSubscriptionTier.forMemberCount(count));
      expect(choices.contains('annual'), count <= 300);
      if (count > 1000) expect(choices, isEmpty);
    }
  });
  test('room filter preserves support requests and flags solicitation', () {
    expect(roomSafetyWarning('I need help dealing with harassment.'), isNull);
    for (final value in [
      'https://invalid.example',
      'text 555 111 2222',
      'send me money',
      'user@invalid.example',
      'go   die'
    ]) {
      expect(roomSafetyWarning(value), isNotNull);
    }
  });
  test(
      'Keychain migrates the legacy session, survives restart and removes it on logout',
      () async {
    final store = ApplePrivateStorage('https://example.supabase.co');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final items = <String, String>{'session': 'old-install'};
    SharedPreferences.setMockInitialValues(
        {'sb-example-auth-token': 'saved', 'unrelated': 'keep'});
    messenger.setMockMethodCallHandler(ApplePrivateStorage.channel,
        (call) async {
      final key = call.arguments['key'] as String;
      if (call.method == 'keychain.read') return items[key];
      if (call.method == 'keychain.write')
        items[key] = call.arguments['value'] as String;
      if (call.method == 'keychain.delete') items.remove(key);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(ApplePrivateStorage.channel, null));
    await store.initialize();
    expect(await store.accessToken(), 'saved');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('sb-example-auth-token'), isFalse);
    expect(prefs.getString('unrelated'), 'keep');
    await store.persistSession('refreshed');
    await store.initialize();
    expect(await store.accessToken(), 'refreshed');
    await store.removePersistedSession();
    expect(await store.hasAccessToken(), isFalse);
  });
  testWidgets(
      'iPhone and iPad access has no external purchase route with large type',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    var refreshes = 0;
    for (final size in [
      const Size(320, 568),
      const Size(393, 852),
      const Size(1024, 1366),
      const Size(1180, 820)
    ]) {
      tester.view.physicalSize = size;
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(MaterialApp(
            theme:
                ThemeData(platform: TargetPlatform.iOS, brightness: brightness),
            home: Scaffold(
                body: MediaQuery(
                    data: MediaQueryData(
                        size: size,
                        padding: const EdgeInsets.only(top: 59, bottom: 34),
                        textScaler: const TextScaler.linear(1.8)),
                    child: AppleAccess(
                        management: ChurchSubscriptionManagement.fromMap({
                          'churchId': 'fixture',
                          'churchName': 'Test church',
                          'memberCount': 31,
                          'subscription': {'status': 'trialing'}
                        }),
                        refresh: () async {
                          refreshes++;
                        })))));
        await tester.pumpAndSettle();
        expect(find.text('Trial active'), findsOneWidget);
        for (final label in [
          'Google Play',
          'Subscribe',
          'Buy',
          'Fygaro',
          'Restore purchases'
        ]) {
          expect(find.textContaining(label), findsNothing);
        }
        final button = find.text('Refresh access');
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
    expect(refreshes, 8);
  });
}
