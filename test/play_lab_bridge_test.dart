import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/services/google_play_church_billing.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../tool/android/play_lab.dart' as lab;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('love.graceconnect/play_billing');
  for (final period in ['monthly', 'quarterly', 'annual']) {
    test(
        'Private $period rehearsal propagates restrictions, restores and blocks duplicate checkout',
        () async {
      final calls = <String>[];
      var owned = false;
      final order = {
        'products': [lab.product],
        'token': 'synthetic-order'
      };
      final plan = {'basePlanId': period, 'offerId': 'one-month-free'};
      final client = SupabaseClient('https://example.invalid', 'fixture',
          headers: const {'x-grace-license-lab': '46'},
          httpClient: MockClient((req) async {
        expect(req.headers['x-grace-license-lab'], '46');
        expect(req.url.path, '/functions/v1/google-play-church-billing');
        final body = jsonDecode(req.body) as Map;
        calls.add(body['action']);
        final result = <String, dynamic>{'testMode': true};
        switch (body['action']) {
          case 'catalog':
            result.addAll({
              'trialBypass': true,
              'productId': lab.product,
              'basePlanIds': [period]
            });
            break;
          case 'begin':
            expect(body['testMode'], true);
            expect(body['churchId'], lab.church);
            expect(body['offerId'], 'one-month-free');
            expect(body['basePlanId'], period);
            result.addAll(
                {...plan, 'checkoutId': 'checkout', 'accountId': 'actor'});
            break;
          case 'verify':
            expect(body['purchaseToken'], order['token']);
            result['state'] = 'active';
            break;
          default:
            fail('Unexpected action');
        }
        return http.Response(jsonEncode(result), 200,
            headers: {'content-type': 'application/json'});
      }));
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await client.dispose();
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add('native-${call.method}');
        switch (call.method) {
          case 'catalog':
            return [
              {...plan, 'price': 'USD 16.99'}
            ];
          case 'restore':
            return owned ? [order] : [];
          case 'purchase':
            expect(call.arguments['offerId'], 'one-month-free');
            expect(call.arguments['accountId'], 'actor');
            expect(call.arguments['checkoutId'], 'checkout');
            owned = true;
            return [order];
          default:
            fail('Unexpected native call');
        }
      });
      final billing = GooglePlayChurchBilling(client: client);
      final catalog = (await billing.catalog(lab.church))!;
      Future<String> attempt() => billing.subscribe(
          churchId: lab.church, catalog: catalog, plan: catalog.plans.single);
      expect(await attempt(), 'testVerified');
      expect(await billing.restore(), 'testVerified');
      expect(await attempt(), 'testVerified');
      expect(calls, [
        'catalog',
        'native-catalog',
        'native-restore',
        'begin',
        'native-purchase',
        'verify',
        'native-restore',
        'verify',
        'native-restore',
        'verify'
      ]);
    });
  }
}
