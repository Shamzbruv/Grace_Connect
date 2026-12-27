import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

typedef PlayPlan = ({String basePlanId, String? offerId, String price});
typedef PlayCatalog = ({
  String productId,
  bool testMode,
  bool trialBypass,
  List<PlayPlan> plans,
  List<String> periods,
});

List<PlayPlan> eligiblePlayPlans(List<dynamic> allowed, List<dynamic> offers) {
  final plans = <PlayPlan>[];
  for (final id in const ['monthly', 'quarterly', 'annual']) {
    if (!allowed.contains(id)) continue;
    final matches = offers.whereType<Map>().where((row) =>
        row['basePlanId'] == id &&
        row['price'] is String &&
        (row['price'] as String).trim().isNotEmpty);
    // Play returns only offers available to this specific Play account.
    for (final offer in const ['one-month-free', null]) {
      final selected = matches.where((row) => row['offerId'] == offer);
      if (selected.length != 1) continue;
      plans.add((
        basePlanId: id,
        offerId: offer,
        price: selected.single['price'] as String
      ));
      break;
    }
  }
  return plans;
}

List<Map> matchingPlayOrders(List<dynamic> rows, String productId) => rows
    .whereType<Map>()
    .where((row) =>
        row['products'] is List &&
        (row['products'] as List).contains(productId))
    .toList();

class GooglePlayChurchBilling {
  GooglePlayChurchBilling({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  static const _channel = MethodChannel('love.graceconnect/play_billing');
  static const _function = 'google-play-church-billing';
  final SupabaseClient _client;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<PlayCatalog?> catalog(String churchId) async {
    final result = await _call('catalog', churchId: churchId);
    final product = result['productId'];
    if (product is! String || result['basePlanIds'] is! List) return null;
    // A distribution build must never open a license-test checkout.
    if (kReleaseMode && result['testMode'] != false) return null;
    final test = result['testMode'] == true;
    final periods = [
      for (final period in const ['monthly', 'quarterly', 'annual'])
        if ((result['basePlanIds'] as List).contains(period)) period,
    ];
    if (periods.isEmpty) return null;
    // Keep server eligibility separate from this device's Play availability.
    // Missing prices and tokens must never enable checkout.
    List<dynamic>? offers;
    try {
      offers = await _channel.invokeListMethod<dynamic>('catalog', {
        'productId': product,
      });
    } on PlatformException {
      if (!test) rethrow;
    }
    final plans = eligiblePlayPlans(periods, offers ?? []);
    return (
      productId: product,
      plans: plans,
      periods: periods,
      testMode: test,
      trialBypass: test && result['trialBypass'] == true
    );
  }

  Future<String> subscribe({
    required String churchId,
    required PlayCatalog catalog,
    required PlayPlan plan,
  }) async {
    if (kReleaseMode && (catalog.testMode || catalog.trialBypass)) {
      throw StateError('Refresh the subscription offer');
    }
    // A Play order may exist before our server has accepted it. Never
    // launch a second checkout while this account already owns the product.
    final owned = await _channel.invokeListMethod<dynamic>('restore');
    if (owned == null) throw StateError('Could not check existing purchases');
    final existing = matchingPlayOrders(owned, catalog.productId);
    if (existing.isNotEmpty) return _verify(existing);
    final checkout = await _call(
      'begin',
      churchId: churchId,
      productId: catalog.productId,
      plan: plan,
      testMode: catalog.testMode,
    );
    if (checkout['testMode'] != catalog.testMode ||
        checkout['basePlanId'] != plan.basePlanId ||
        checkout['offerId'] != plan.offerId) {
      throw StateError('Refresh the subscription offer');
    }
    final purchases = await _channel.invokeListMethod<dynamic>('purchase', {
      'productId': catalog.productId,
      'basePlanId': plan.basePlanId,
      'offerId': plan.offerId,
      'price': plan.price,
      'accountId': checkout['accountId'],
      'checkoutId': checkout['checkoutId'],
    });
    return _verify(purchases);
  }

  Future<String> restore() async {
    final purchases = await _channel.invokeListMethod<dynamic>('restore');
    return _verify(purchases);
  }

  Future<String> _verify(List<dynamic>? purchases) async {
    var found = false;
    var pending = false;
    var verified = false;
    for (final purchase in (purchases ?? const []).whereType<Map>()) {
      final products =
          (purchase['products'] as List?)?.whereType<String>() ?? [];
      if (!products.any(
        (product) => product.startsWith('grace_connect_tier_'),
      )) {
        continue;
      }
      final token = purchase['token'] as String?;
      if (token == null || token.isEmpty) return 'unmatched';
      found = true;
      if (purchase['pending'] == true) {
        pending = true;
        continue;
      }
      try {
        final response = await _call('verify', purchaseToken: token);
        if (response['state'] == 'pending') {
          pending = true;
        } else if (response['testMode'] == true) {
          return 'testVerified';
        } else {
          verified = true;
        }
      } on FunctionException catch (error) {
        if (error.status != 409) rethrow;
        // The Play account can hold a past purchase for another Grace Connect login.
      }
    }
    if (verified) return 'verified';
    if (pending) return 'pending';
    return found ? 'unmatched' : 'empty';
  }

  static Future<bool> manage() => launchUrl(
        Uri.https('play.google.com', '/store/account/subscriptions', {
          'package': 'love.graceconnect',
        }),
        mode: LaunchMode.externalApplication,
      );

  Future<Map<String, dynamic>> _call(
    String action, {
    String? churchId,
    String? productId,
    PlayPlan? plan,
    bool? testMode,
    String? purchaseToken,
  }) async {
    final response = await _client.functions.invoke(
      _function,
      body: {
        'action': action,
        if (churchId != null) 'churchId': churchId,
        if (productId != null) 'productId': productId,
        if (plan != null) ...{
          'basePlanId': plan.basePlanId,
          'offerId': plan.offerId,
          'testMode': testMode,
        },
        if (purchaseToken != null) 'purchaseToken': purchaseToken,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }
}
