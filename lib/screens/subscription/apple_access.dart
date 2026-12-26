import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../models/church_subscription_management.dart';
import '../../services/apple_private_storage.dart';

const sandboxEnabled =
    kDebugMode && bool.fromEnvironment('GRACE_STOREKIT_SANDBOX');

List<String> applePeriods(ChurchSubscriptionTier tier) {
  if (tier.customQuote ||
      !ChurchSubscriptionTier.all
          .any((t) => t.code == tier.code && t.maxMembers == tier.maxMembers)) {
    return const [];
  }
  return [
    'monthly',
    'quarterly',
    if ((tier.maxMembers ?? 1001) <= 300) 'annual'
  ];
}

class AppleAccess extends StatelessWidget {
  const AppleAccess(
      {super.key,
      required this.management,
      required this.refresh,
      this.preview = false});
  final ChurchSubscriptionManagement management;
  final Future<void> Function() refresh;
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sub = management.subscription;
    final end = sub?.currentPeriodEnd?.toLocal();
    final active = sub?.isCurrentlyActive == true;
    return SafeArea(
        child: RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  Text('Church access', style: text.headlineSmall),
                  const SizedBox(height: 12),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                    active
                                        ? Icons.verified_outlined
                                        : Icons.info_outline,
                                    size: 32),
                                const SizedBox(height: 12),
                                Text(management.churchName,
                                    style: text.titleLarge),
                                Text(active
                                    ? (sub?.status == 'trialing'
                                        ? 'Trial active'
                                        : 'Access active')
                                    : 'No current access confirmed'),
                                if (end != null)
                                  Text(
                                      'Period ends ${MaterialLocalizations.of(context).formatFullDate(end)}'),
                                Text('${management.memberCount} members'),
                                const SizedBox(height: 12),
                                const Text(
                                    'Your church account works across your devices. Contact your church administrator if your access looks incorrect.'),
                                TextButton.icon(
                                    onPressed: refresh,
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Refresh access')),
                              ]))),
                  if (preview)
                    const Text(
                        'Sample account · No transactions or changes to church access.'),
                  if (!preview && sandboxEnabled && ApplePrivateStorage.enabled)
                    _Sandbox(
                        key: ValueKey(management.churchId),
                        management: management),
                ])));
  }
}

class _Sandbox extends StatefulWidget {
  const _Sandbox({super.key, required this.management});
  final ChurchSubscriptionManagement management;
  @override
  State<_Sandbox> createState() => _SandboxState();
}

class _SandboxState extends State<_Sandbox> {
  final bridge = ApplePrivateStorage.channel;
  bool busy = false;
  String note = 'Sandbox only. Church access stays unchanged.';
  List<Map> rows = [];
  String get tier =>
      widget.management.calculatedTier.code.replaceFirst('tier_', '');
  @override
  void initState() {
    super.initState();
    bridge.setMethodCallHandler((call) async {
      if (call.method == 'transaction' && call.arguments is String) {
        try {
          await verify(call.arguments as String);
        } catch (_) {
          message('Restore to retry verification.');
        }
      }
    });
    unawaited(run('catalog'));
  }

  @override
  void dispose() {
    bridge.setMethodCallHandler(null);
    super.dispose();
  }

  void message(String value) {
    if (mounted) setState(() => note = value);
  }

  Future<Map> server(String action, {String? signed, String? product}) async {
    final result = await Supabase.instance.client.functions
        .invoke('apple-church-sandbox', body: {
      'action': action,
      'churchId': widget.management.churchId,
      if (product != null) 'product': product,
      if (signed != null) 'signedTransaction': signed
    });
    if (result.data is! Map || result.data['sandbox'] != true) {
      throw StateError('Sandbox verification required');
    }
    return result.data as Map;
  }

  Future<void> verify(String signature) async {
    final saved = await server('verify', signed: signature);
    if (saved['transactionId'] is! String) {
      throw StateError('Unverified transaction');
    }
    await bridge.invokeMethod<void>('finish', {'id': saved['transactionId']});
    message('Sandbox verified · ${saved['state']}');
  }

  Future<void> run(String action, [Map? item]) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (action == 'catalog') {
        final available =
            await bridge.invokeListMethod<dynamic>('catalog', {'tier': tier});
        if (mounted) {
          setState(() => rows = (available ?? [])
              .whereType<Map>()
              .where((m) => applePeriods(widget.management.calculatedTier)
                  .any((p) => m['id'] == 'love.graceconnect.tier_$tier.$p'))
              .toList());
        }
        return;
      }
      if (action == 'manage') {
        await bridge.invokeMethod<void>('manage');
        return;
      }
      final args = {'tier': tier};
      if (item != null) {
        final checkout = await server('begin', product: item['id'] as String);
        if (!mounted) return;
        args.addAll({
          'id': item['id'] as String,
          'price': item['price'] as String,
          'trial': item['trial'].toString(),
          'token': checkout['token'] as String
        });
      }
      final value = await bridge.invokeMethod<String>(action, args);
      if (value == null) {
        message(action == 'restore'
            ? 'No current Apple subscription.'
            : 'Cancelled.');
        return;
      }
      if (value == 'pending') {
        message('Awaiting approval.');
        return;
      }
      await verify(value);
    } catch (_) {
      message(
          'Sandbox unavailable. Check your account or retry Restore purchases.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(note),
        if (busy) const LinearProgressIndicator(),
        for (final item in rows)
          OutlinedButton(
              onPressed: busy ? null : () => run('purchase', item),
              child: Text(
                  '${item['trial'] == true ? "One month free, then " : ""}${item['price']} ${item['id'].toString().split('.').last}')),
        const Text(
            'Renews automatically until cancelled. Manage subscriptions with Apple.'),
        TextButton(
            onPressed: busy ? null : () => run('restore'),
            child: const Text('Restore purchases')),
        TextButton(
            onPressed: busy ? null : () => run('manage'),
            child: const Text('Manage subscriptions'))
      ]);
}
