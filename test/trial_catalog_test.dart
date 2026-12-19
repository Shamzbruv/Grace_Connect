import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/models/church_subscription_management.dart';
import 'package:grace_connect/screens/subscription/google_play_subscription_panel.dart';
import 'package:grace_connect/services/google_play_church_billing.dart';

class _Billing extends Fake implements GooglePlayChurchBilling {
  bool authorized = true;
  bool fail = false;
  bool test = true;
  int count = 0;
  int queries = 0;

  @override
  Future<PlayCatalog?> catalog(String churchId) async {
    queries++;
    if (fail) throw PlatformException(code: 'offline');
    if (!authorized) return null;
    const periods = ['monthly', 'quarterly', 'annual'];
    return (
      testMode: test,
      trialBypass: true,
      periods: periods,
      productId: 'grace_connect_tier_0_50',
      plans: [
        for (final id in periods.take(count))
          (basePlanId: id, price: 'JMD 100', offerId: 'one-month-free'),
      ]
    );
  }
}

void main() {
  final trial = ChurchSubscriptionManagement.fromMap({
    'churchId': 'sample',
    'memberCount': 15,
    'subscription': {
      'status': 'trialing',
      'autoRenews': false,
      'source': 'external_invoice'
    },
  });
  Widget panel(_Billing billing, ChurchSubscriptionManagement management) =>
      MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: GooglePlaySubscriptionPanel(
                      management: management,
                      billing: billing,
                      onRefresh: () async {}))));
  testWidgets(
      'active test trial sees retry, missing periods and live prices on resume',
      (tester) async {
    final billing = _Billing()..fail = true;
    await tester.pumpWidget(panel(billing, trial));
    await tester.pumpAndSettle();
    expect(find.text('Retry Google Play'), findsOneWidget);
    billing.fail = false;
    await tester.tap(find.text('Retry Google Play'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Unavailable on this Play account'),
        findsNWidgets(3));
    expect(find.byType(PlayPlanButton), findsNothing);
    billing.count = 1;
    await tester.tap(find.text('Retry Google Play'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayPlanButton), findsOneWidget);
    expect(find.textContaining('Unavailable on this Play account'),
        findsNWidgets(2));
    billing.count = 3;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(billing.queries, 4);
    for (final period in ['Monthly', 'Quarterly', 'Annual']) {
      expect(find.text('Test $period in Google Play'), findsOneWidget);
    }
    expect(find.textContaining('First month free'), findsNWidgets(3));
    expect(trial.subscription!.isCurrentlyActive, isTrue);
    expect(find.text('Retry Google Play'), findsNothing);
    billing.authorized = false;
    await tester.pumpWidget(panel(
        billing,
        ChurchSubscriptionManagement.fromMap({
          'churchId': 'sample',
          'memberCount': 15,
          'subscription': {'status': 'trialing'},
        })));
    await tester.pumpAndSettle();
    expect(find.byType(PlayPlanButton), findsNothing);
    expect(billing.queries, 5);
  });
  testWidgets(
      'no bypass for another church, production, paid or auto-renewing access',
      (tester) async {
    final billing = _Billing()
      ..count = 3
      ..authorized = false;
    await tester.pumpWidget(panel(billing, trial));
    await tester.pumpAndSettle();
    expect(find.byType(PlayPlanButton), findsNothing);
    billing.authorized = true;
    for (final (status, renews, test) in [
      ('trialing', false, false),
      ('active', false, true),
      ('trialing', true, true)
    ]) {
      billing.test = test;
      await tester.pumpWidget(panel(
          billing,
          ChurchSubscriptionManagement.fromMap({
            'churchId': 'sample',
            'memberCount': 15,
            'subscription': {'status': status, 'autoRenews': renews},
          })));
      await tester.pumpAndSettle();
      expect(find.byType(PlayPlanButton), findsNothing);
    }
  });
}
