import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/services/google_play_church_billing.dart';
import 'package:grace_connect/screens/subscription/google_play_subscription_panel.dart';

void main() {
  const all = ['monthly', 'quarterly', 'annual'];
  final offers = [
    for (final id in all)
      for (final offer in [null, 'one-month-free', 'other'])
        {'basePlanId': id, 'offerId': offer, 'price': 'JMD 500'},
  ];
  test('Play eligibility and server tier jointly limit checkout', () {
    final plans = eligiblePlayPlans(all, offers);
    expect(plans.map((p) => p.basePlanId), all);
    expect(plans.every((p) => p.offerId == 'one-month-free'), isTrue);
    expect(eligiblePlayPlans(all.take(2).toList(), offers), plans.take(2));
    expect(eligiblePlayPlans(all, []), isEmpty);
    expect(eligiblePlayPlans(all, [offers[2]]), isEmpty);
    expect(eligiblePlayPlans(all, [offers.first]).single.offerId, isNull);
  });
  testWidgets('trial and regular offers disclose localized renewal periods',
      (tester) async {
    for (final plan in eligiblePlayPlans(all, offers)) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: PlayPlanButton(
                  plan: plan, testing: true, onPressed: () {}))));
      final period = {
        'monthly': 'each month',
        'quarterly': 'every 3 months',
        'annual': 'each year'
      }[plan.basePlanId];
      expect(
          find.text('First month free, then JMD 500 $period'), findsOneWidget);
      expect(find.textContaining('Test '), findsOneWidget);
    }
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PlayPlanButton(
                plan: eligiblePlayPlans(all, [offers.first]).single,
                testing: false,
                onPressed: () {}))));
    expect(find.text('JMD 500 each month'), findsOneWidget);
    expect(find.textContaining('free'), findsNothing);
  });
}
