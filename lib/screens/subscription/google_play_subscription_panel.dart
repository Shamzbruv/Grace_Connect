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
  });

  final ChurchSubscriptionManagement management;
  final Future<void> Function() onRefresh;

  @override
  State<GooglePlaySubscriptionPanel> createState() =>
      _GooglePlaySubscriptionPanelState();
}

class _GooglePlaySubscriptionPanelState
    extends State<GooglePlaySubscriptionPanel> {
  final _billing = GooglePlayChurchBilling();
  late Future<GooglePlayPlan?> _catalog;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void didUpdateWidget(GooglePlaySubscriptionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.management.calculatedTier.code !=
            widget.management.calculatedTier.code ||
        oldWidget.management.churchId != widget.management.churchId) {
      _loadCatalog();
    }
  }

  void _loadCatalog() {
    _catalog = _billing.catalog(widget.management.churchId);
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
        if (error.code == 'offer_unavailable') setState(_loadCatalog);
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
    return FutureBuilder<GooglePlayPlan?>(
      future: _catalog,
      builder: (context, snapshot) {
        final offer = snapshot.data;
        final canStart =
            offer != null &&
            subscription?.isCurrentlyActive != true &&
            (!fromPlay || subscription?.autoRenews != true);
        if (!fromPlay && offer == null) {
          if (snapshot.hasError ||
              snapshot.connectionState == ConnectionState.done) {
            if (widget.management.calculatedTier.customQuote ||
                subscription?.isCurrentlyActive == true) {
              return const SizedBox.shrink();
            }
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Google Play checkout is currently unavailable for this church.',
                    ),
                    if (snapshot.hasError)
                      TextButton(
                        onPressed: () => setState(_loadCatalog),
                        child: const Text('Retry Google Play'),
                      ),
                  ],
                ),
              ),
            );
          }
          return const SizedBox.shrink();
        }
        if (!fromPlay && !canStart) return const SizedBox.shrink();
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
                if (offer != null && canStart) ...[
                  Text(
                    offer.trial
                        ? '1 month free, then ${offer.price} per month for '
                              '${widget.management.calculatedTier.label}.'
                        : '${offer.price} per month for '
                              '${widget.management.calculatedTier.label}.',
                  ),
                  const Text('Renews monthly until cancelled in Google Play.'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _process(
                            () => _billing.subscribe(
                              churchId: widget.management.churchId,
                              productId: offer.productId,
                              basePlanId: offer.basePlanId,
                              trial: offer.trial,
                            ),
                          ),
                    child: Text(
                      offer.trial
                          ? 'Start free trial with Google Play'
                          : 'Subscribe with Google Play',
                    ),
                  ),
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
