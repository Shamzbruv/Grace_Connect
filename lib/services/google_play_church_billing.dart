import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

typedef GooglePlayPlan = ({
  String productId,
  String basePlanId,
  String price,
  bool trial,
});

class GooglePlayChurchBilling {
  GooglePlayChurchBilling({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  static const _channel = MethodChannel('love.graceconnect/play_billing');
  static const _function = 'google-play-church-billing';
  final SupabaseClient _client;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<GooglePlayPlan?> catalog(String churchId) async {
    final result = await _call('catalog', churchId: churchId);
    final productId = result['productId'] as String?;
    final basePlanId = result['basePlanId'] as String?;
    if (productId == null || basePlanId == null) return null;

    final offer = await _channel.invokeMapMethod<String, dynamic>('catalog', {
      'productId': productId,
      'basePlanId': basePlanId,
    });
    final price = offer?['price'] as String?;
    if (price == null) return null;
    return (
      productId: productId,
      basePlanId: basePlanId,
      price: price,
      trial: offer?['trial'] == true,
    );
  }

  Future<String> subscribe({
    required String churchId,
    required String productId,
    required String basePlanId,
    required bool trial,
  }) async {
    final checkout = await _call(
      'begin',
      churchId: churchId,
      productId: productId,
    );
    final purchases = await _channel.invokeListMethod<dynamic>('purchase', {
      'productId': productId,
      'basePlanId': basePlanId,
      'trial': trial,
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
      if (token == null) continue;
      found = true;
      if (purchase['pending'] == true) {
        pending = true;
        continue;
      }
      try {
        final response = await _call('verify', purchaseToken: token);
        if (response['state'] == 'pending') {
          pending = true;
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
    String? purchaseToken,
  }) async {
    final response = await _client.functions.invoke(
      _function,
      body: {
        'action': action,
        if (churchId != null) 'churchId': churchId,
        if (productId != null) 'productId': productId,
        if (purchaseToken != null) 'purchaseToken': purchaseToken,
      },
    );
    return Map<String, dynamic>.from(response.data as Map);
  }
}
