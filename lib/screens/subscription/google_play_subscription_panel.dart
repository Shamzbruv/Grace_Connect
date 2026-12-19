import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/church_subscription_management.dart';
import '../../services/google_play_church_billing.dart';

class GooglePlaySubscriptionPanel extends StatefulWidget {
  const GooglePlaySubscriptionPanel({
    super.key,
    required this.management,
    required this.onRefresh,
    this.billing,
  });

  final GooglePlayChurchBilling? billing;
  final ChurchSubscriptionManagement management;
  final Future<void> Function() onRefresh;

  @override
  State<GooglePlaySubscriptionPanel> createState() =>
      _GooglePlaySubscriptionPanelState();
}

class _GooglePlaySubscriptionPanelState
    extends State<GooglePlaySubscriptionPanel> with WidgetsBindingObserver {
  late final _billing = widget.billing ?? GooglePlayChurchBilling();
  late Future<PlayCatalog?> _catalog;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCatalog();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) setState(_loadCatalog);
  }

  @override
  void didUpdateWidget(GooglePlaySubscriptionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.management != widget.management) _loadCatalog();
  }

  void _loadCatalog() {
    _catalog = _billing
        .catalog(widget.management.churchId)
        .timeout(const Duration(seconds: 25));
  }

  Future<void> _process(
    Future<String> Function() action, {
    bool restore = false,
  }) async {
    setState(() => _busy = true);
    try {
      final result = await action();
      if (!mounted) return;
      switch (result) {
        case 'verified':
          _message('Google Play purchase synced.');
          await widget.onRefresh();
        case 'testVerified':
          _message('Test purchase synced. Your church access is unchanged.');
          await widget.onRefresh();
        case 'pending':
          _message('Google Play is still processing your payment.');
        case 'unmatched':
          _message(
            'Sign in as the church leader who started this purchase and try again.',
          );
        case 'empty':
          if (restore) {
            _message(
              'No Grace Connect subscription was found in this Google Play account.',
            );
          }
      }
    } on FunctionException catch (error) {
      if (mounted) {
        final detail = error.details;
        final message = detail is Map ? detail['error'] : null;
        _message(
          message is String
              ? message
              : 'Google Play billing is temporarily unavailable.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        if (error.code == 'offer_changed') setState(_loadCatalog);
        _message(error.message ?? 'Google Play checkout is unavailable.');
      }
    } catch (_) {
      if (mounted) {
        _message('Could not refresh the subscription. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final subscription = widget.management.subscription;
    final fromPlay = subscription?.source == 'google_play';
    return FutureBuilder<PlayCatalog?>(
      future: _catalog,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        // FutureBuilder retains the previous snapshot during a refresh.
        final offer = loading ? null : snapshot.data;
        final active = subscription?.isCurrentlyActive == true;
        final trial = subscription?.status == 'trialing' &&
            subscription?.autoRenews != true &&
            !fromPlay;
        final canStart = offer != null &&
            (!active || (trial && offer.testMode && offer.trialBypass)) &&
            (!fromPlay || subscription?.autoRenews != true);
        if (!fromPlay &&
            (widget.management.calculatedTier.customQuote ||
                (active && !trial) ||
                (active && !loading && !snapshot.hasError && !canStart))) {
          return const SizedBox.shrink();
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Google Play subscription',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (loading) ...[
                  const Text('Checking available plans…'),
                  const LinearProgressIndicator(),
                ] else if (snapshot.hasError ||
                    (!fromPlay && offer == null)) ...[
                  Text(snapshot.hasError
                      ? 'Could not load Google Play plans. Check your connection and try again.'
                      : 'Google Play checkout is currently unavailable for this church.'),
                  TextButton(
                      onPressed: _busy ? null : () => setState(_loadCatalog),
                      child: const Text('Retry Google Play')),
                ] else if (offer != null && canStart) ...[
                  if (offer.testMode)
                    const Text(
                        'Test mode only. Use a Google Play license tester and a test card. Cancel if a real payment method appears. Your existing access will not change.'),
                  Text(widget.management.calculatedTier.label),
                  if (trial && active)
                    const Text('Your existing church trial stays in place.'),
                  for (final period in offer.periods)
                    if (offer.plans
                            .where((p) => p.basePlanId == period)
                            .firstOrNull
                        case final plan?)
                      PlayPlanButton(
                        plan: plan,
                        testing: offer.testMode,
                        onPressed: _busy
                            ? null
                            : () => _process(
                                  () => _billing.subscribe(
                                    churchId: widget.management.churchId,
                                    catalog: offer,
                                    plan: plan,
                                  ),
                                ),
                      )
                    else
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                              '${period[0].toUpperCase()}${period.substring(1)} · Unavailable on this Play account')),
                  if (offer.plans.length < offer.periods.length) ...[
                    const Text(
                        'Install Grace Connect from Google Play and check that the correct Play account is selected.'),
                    TextButton(
                        onPressed: _busy ? null : () => setState(_loadCatalog),
                        child: const Text('Retry Google Play')),
                  ],
                  if (offer.plans.isNotEmpty)
                    const Text(
                        'Renews automatically at the price shown unless cancelled in Google Play.'),
                ],
                if (fromPlay)
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final opened =
                                await GooglePlayChurchBilling.manage();
                            if (!opened && mounted) {
                              _message(
                                'Could not open Google Play subscriptions.',
                              );
                            }
                          },
                    child: const Text('Manage in Google Play'),
                  ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _process(_billing.restore, restore: true),
                  child: const Text('Restore Google Play purchases'),
                ),
                if (_busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PlayPlanButton extends StatelessWidget {
  const PlayPlanButton(
      {super.key,
      required this.plan,
      required this.testing,
      required this.onPressed});
  final PlayPlan plan;
  final bool testing;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final (label, interval) = switch (plan.basePlanId) {
      'annual' => ('Annual', 'each year'),
      'quarterly' => ('Quarterly', 'every 3 months'),
      'monthly' => ('Monthly', 'each month'),
      _ => throw ArgumentError.value(plan.basePlanId),
    };
    final trial = plan.offerId == 'one-month-free';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            '${trial ? "First month free, then " : ""}${plan.price} $interval'),
        FilledButton(
          onPressed: onPressed,
          child: Text(testing
              ? 'Test $label in Google Play'
              : 'Choose $label in Google Play'),
        ),
      ]),
    );
  }
}
