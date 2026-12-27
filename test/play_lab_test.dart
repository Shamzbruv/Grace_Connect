import 'package:flutter_test/flutter_test.dart';
import '../tool/android/play_lab.dart' as lab;

void main() {
  const status = {
    'testMode': true,
    'permitted': true,
    'churchId': lab.church,
    'canStart': true
  };
  for (final period in ['monthly', 'quarterly', 'annual']) {
    final plan =
        (basePlanId: period, offerId: 'one-month-free', price: 'USD 16.99');
    final catalog = (
      testMode: true,
      productId: lab.product,
      trialBypass: true,
      plans: [plan],
      periods: [period]
    );
    test(
        'License lab requires current church, authorization and fresh $period free offer',
        () {
      expect(lab.eligible(status, catalog, plan), isTrue);
      for (final k in status.keys) {
        expect(lab.eligible({...status, k: false}, catalog, plan), isFalse);
      }
      expect(lab.eligible(status, null, plan), isFalse);
      expect(
          lab.eligible(
              status,
              (
                testMode: false,
                productId: lab.product,
                trialBypass: true,
                plans: [plan],
                periods: [period]
              ),
              plan),
          isFalse);
      expect(
          lab.eligible(status, catalog,
              (basePlanId: period, offerId: plan.offerId, price: 'USD 19')),
          isFalse);
      final paid = (basePlanId: period, offerId: null, price: plan.price);
      expect(
          lab.eligible(
              status,
              (
                testMode: true,
                productId: lab.product,
                trialBypass: true,
                plans: [paid],
                periods: [period]
              ),
              paid),
          isFalse);
    });
  }
}
