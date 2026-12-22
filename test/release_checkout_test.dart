import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/services/google_play_church_billing.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('love.graceconnect/play_billing');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test(
      '25 eligible trial checkouts round-trip the exact tier, offer and period without contacting Play',
      () async {
    const tiers = [
      '0_50',
      '51_100',
      '101_150',
      '151_200',
      '201_300',
      '301_400',
      '401_500',
      '501_700',
      '701_900',
      '901_1000'
    ];
    var verified = 0;
    var ownershipChecks = 0;
    for (final (index, tier) in tiers.indexed) {
      final product = 'grace_connect_tier_$tier';
      final periods = ['monthly', 'quarterly', if (index < 5) 'annual'];
      String? expected;
      final client = SupabaseClient('https://preview.invalid', 'sample',
          httpClient: MockClient((request) async {
        expect(request.url.path, endsWith('/google-play-church-billing'));
        final body = jsonDecode(request.body);
        final action = body['action'];
        if (action == 'begin') {
          expect(body['churchId'], 'sample');
          expect(body['productId'], product);
          expect(body['basePlanId'], expected);
          expect(body['offerId'], 'one-month-free');
          expect(body['testMode'], isTrue);
        } else if (action == 'verify') {
          expect(body['purchaseToken'], 'simulated-$expected');
          verified++;
        } else {
          expect(action, 'catalog');
        }
        return http.Response(
            jsonEncode({
              'testMode': true,
              'trialBypass': true,
              'productId': product,
              'basePlanIds': periods,
              'basePlanId': expected,
              'offerId': 'one-month-free',
              'accountId': 'sample',
              'checkoutId': 'local'
            }),
            200,
            headers: {'Content-Type': 'application/json'});
      }));
      final billing = GooglePlayChurchBilling(client: client);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'restore') {
          expect(call.arguments, isNull);
          ownershipChecks++;
          return <Map<String, dynamic>>[];
        }
        final args = call.arguments as Map;
        expect(args['productId'], product);
        if (call.method == 'catalog') {
          return [
            for (final id in ['monthly', 'quarterly', 'annual'])
              for (final offer in [null, 'one-month-free'])
                {'basePlanId': id, 'offerId': offer, 'price': 'JMD 500'}
          ];
        }
        expect(call.method, 'purchase');
        expect(args['basePlanId'], expected);
        expect(args['price'], 'JMD 500');
        expect(args['offerId'], 'one-month-free');
        expect(args['checkoutId'], 'local');
        return [
          {
            'products': [product],
            'token': 'simulated-$expected'
          }
        ];
      });
      final catalog = (await billing.catalog('sample'))!;
      expect(catalog.trialBypass, isTrue);
      expect(catalog.plans.map((p) => p.basePlanId), periods);
      for (final plan in catalog.plans) {
        expected = plan.basePlanId;
        expect(
            await billing.subscribe(
                churchId: 'sample', catalog: catalog, plan: plan),
            'testVerified');
      }
      await client.dispose();
    }
    expect(ownershipChecks, 25);
    expect(verified, 25);
  });
}
