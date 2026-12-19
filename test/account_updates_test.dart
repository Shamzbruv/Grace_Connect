import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/screens/account_updates.dart';
import 'package:grace_connect/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Notifications extends Fake implements NotificationService {
  bool allowed = true;
  final reminders = <String>[];

  @override
  Future<bool> hasPushPermission() async => allowed;
  @override
  Future<void> showUpdateReminder(String build) async => reminders.add(build);
}

class _Inbox implements PolicyInbox {
  @override
  String account = 'first';
  final recorded = <bool>[];
  String path = 'privacy.html';
  bool current = true;
  bool canOpen = true;
  @override
  Future<List<Map<String, dynamic>>> load() async => [
        {
          'id': 'test',
          'title': 'Privacy',
          'summary': 'Read changes',
          'version': '2',
          'path': path,
          'current': current,
          'ack': recorded.contains(true) ? 'today' : null
        }
      ];
  @override
  Future<bool> open(Uri url) async {
    expect(url.toString(), 'https://graceconnect.love/privacy.html');
    return canOpen;
  }

  @override
  Future<void> record(String id, bool acknowledge) async {
    expect(id, 'test');
    recorded.add(acknowledge);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('de.ffuf.in_app_update/methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const review = 'Review';
  const check = 'Check for update';
  final calls = <String>[];
  var code = 46;
  var available = 2;
  var denied = false;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    code = 46;
    available = 2;
    denied = false;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'startFlexibleUpdate' && denied) {
        throw PlatformException(code: 'USER_DENIED_UPDATE');
      }
      if (call.method != 'checkForUpdate') return null;
      return {
        'updateAvailability': available,
        'availableVersionCode': code,
        'flexibleAllowed': true,
        'immediateAllowed': false,
        'installStatus': 0,
        'updatePriority': 0,
        'packageName': 'love.graceconnect'
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
      'account push types resolve to internal routes even without route metadata',
      () {
    for (final (kind, path) in [
      ('policy_update', '/policy-updates'),
      ('app_update', '/app-update')
    ]) {
      for (final route in [null, path]) {
        expect(
            NotificationService.resolveRoute(
                route: route,
                type: kind,
                entityTable: 'gc_notices',
                entityId: 'sample'),
            path);
      }
    }
  });

  testWidgets(
      'launch and resume check once per interval and remind once per build even after restart',
      (tester) async {
    final service = _Notifications();
    var now = DateTime.utc(2026);
    final checker =
        PlayReleaseChecker(notifications: service, clock: () => now);
    await tester.pumpWidget(MaterialApp(
        navigatorKey: NotificationService.navigatorKey,
        home: const Scaffold(),
        routes: {'/app-update': (_) => const PlayUpdateScreen()}));
    await checker.check();
    await tester.pumpAndSettle();
    expect(find.text(review), findsOneWidget);
    await checker.check();
    expect(calls.length, 1);
    now = now.add(const Duration(minutes: 31));
    await checker.check();
    expect(calls.length, 2);
    await PlayReleaseChecker(notifications: service).check();
    expect(service.reminders, ['46']);
    await tester.tap(find.text(review));
    await tester.pumpAndSettle();
    expect(find.text(check), findsOneWidget);
    service.allowed = false;
    code++;
    await PlayReleaseChecker(notifications: service).check();
    await tester.pumpAndSettle();
    expect(find.text(review), findsOneWidget);
    expect(service.reminders, ['46']);
    available = 1;
    code++;
    service.allowed = true;
    await PlayReleaseChecker(notifications: service).check();
    expect(service.reminders, ['46']);
  });

  testWidgets(
      'updated phone, cancelled flexible update, retry and explicit restart',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PlayUpdateScreen()));
    available = 1;
    await tester.tap(find.text(check));
    await tester.pumpAndSettle();
    expect(find.textContaining('no newer version'), findsOneWidget);
    available = 2;
    denied = true;
    await tester.tap(find.text(check));
    await tester.pumpAndSettle();
    expect(find.textContaining('Update paused'), findsOneWidget);
    denied = false;
    await tester.tap(find.text(check));
    await tester.pumpAndSettle();
    expect(calls.last, 'startFlexibleUpdate');
    await tester.tap(find.text('Restart and install'));
    await tester.pumpAndSettle();
    expect(calls.last, 'completeFlexibleUpdate');
  });

  testWidgets(
      'read is distinct from acknowledgement and failed opens do not count',
      (tester) async {
    final inbox = _Inbox()..canOpen = false;
    await tester.pumpWidget(MaterialApp(home: PolicyUpdates(inbox: inbox)));
    await tester.pumpAndSettle();
    final read = find.text('Read full document');
    final ack = find.text('I have read this version');
    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(inbox.recorded, isEmpty);
    expect(
        tester
            .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'I have read this version'))
            .onPressed,
        isNull);
    inbox.canOpen = true;
    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(inbox.recorded, [false]);
    await tester.tap(ack);
    await tester.pumpAndSettle();
    expect(inbox.recorded, [false, true]);
    expect(find.text('Acknowledged'), findsOneWidget);
    expect(ack, findsNothing);
  });

  testWidgets(
      'invalid path, superseded notice and changed account cannot acknowledge',
      (tester) async {
    final inbox = _Inbox()..path = '../outside.html';
    await tester.pumpWidget(MaterialApp(home: PolicyUpdates(inbox: inbox)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Read full document'));
    await tester.pumpAndSettle();
    expect(inbox.recorded, isEmpty);
    inbox.current = false;
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('Archived version'), findsOneWidget);
    expect(find.text('I have read this version'), findsNothing);
    inbox.account = 'second';
    await tester.pumpWidget(MaterialApp(home: PolicyUpdates(inbox: inbox)));
    await tester.pumpAndSettle();
    expect(find.text('Privacy'), findsNothing);
  });
}
