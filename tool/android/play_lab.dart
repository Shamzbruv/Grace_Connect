// Standalone profile build for an enrolled Play license tester. Never a release entrypoint.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:grace_connect/services/google_play_church_billing.dart';

const church = 'church_ebe10d6cacb74f7e8ca7f378f4b3b319';
const product = 'grace_connect_tier_0_50';
const key = String.fromEnvironment('GC_PUBLIC_KEY');
const tester = String.fromEnvironment('GC_PLAY_TESTER');

bool eligible(Map state, PlayCatalog? catalog, PlayPlan plan) {
  return state['testMode'] == true &&
      state['permitted'] == true &&
      state['churchId'] == church &&
      state['canStart'] == true &&
      catalog != null &&
      catalog.testMode &&
      catalog.trialBypass &&
      catalog.productId == product &&
      catalog.plans.contains(plan) &&
      plan.offerId == 'one-month-free' &&
      const ['monthly', 'quarterly', 'annual'].contains(plan.basePlanId);
}

void main() {
  if (!kProfileMode ||
      key.isEmpty ||
      tester.isEmpty ||
      !GooglePlayChurchBilling.supported) {
    runApp(const MaterialApp(
        home: Scaffold(body: Center(child: Text('License lab disabled')))));
    return;
  }
  runApp(MaterialApp(
      theme: ThemeData(colorSchemeSeed: const Color(0xff006455)),
      home: const Lab()));
}

class Lab extends StatefulWidget {
  const Lab({super.key});
  @override
  State<Lab> createState() => _LabState();
}

class _LabState extends State<Lab> {
  final client = SupabaseClient('https://nimgsgnkcvddomrgkawb.supabase.co', key,
      headers: const {'x-grace-license-lab': '46'});
  late final billing = GooglePlayChurchBilling(client: client);
  final email = TextEditingController(), password = TextEditingController();
  PlayCatalog? catalog;
  Map state = {};
  bool busy = false, confirmed = false;
  String notice = '';
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    client.dispose();
    super.dispose();
  }

  Future<void> work(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      notice = '';
    });
    try {
      await fn();
    } catch (_) {
      state = {};
      catalog = null;
      notice =
          'Access or verification unavailable. Check the developer login, test mode and Play connection. Restore before retrying.';
    } finally {
      password.clear();
      if (mounted) {
        setState(() {
          busy = false;
          confirmed = false;
        });
      }
    }
  }

  Future<Map> status() async {
    final result = await client.functions.invoke('google-play-church-billing',
        body: {'action': 'license_status', 'churchId': church});
    final data = result.data;
    if (data is! Map ||
        data['testMode'] != true ||
        data['permitted'] != true ||
        data['churchId'] != church) {
      throw StateError('Not eligible');
    }
    return data;
  }

  Future<void> refresh() async {
    state = await status();
    catalog = await billing.catalog(church);
    if (catalog?.testMode != true || catalog?.productId != product) {
      throw StateError('Test offer unavailable');
    }
  }

  Future<void> purchase(PlayPlan plan) async {
    if (!confirmed || !eligible(await status(), catalog, plan) || !mounted) {
      return;
    }
    final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('License test only'),
                content: SingleChildScrollView(
                    child: Text(
                        'Bull Bay NTCOG · ${plan.basePlanId}\nOne-month free offer, then ${plan.price} per billing period. Play accelerates test periods.\n\nVerify $tester and “Test card, always approves” on the next Google screen. Cancel if a real payment method appears, even if today’s price is zero.')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Inspect Play sheet'))
                ]));
    if (accepted != true || !mounted) return;
    await refresh();
    if (!eligible(state, catalog, plan)) {
      throw StateError('Offer changed');
    }
    notice = await billing.subscribe(
        churchId: church, catalog: catalog!, plan: plan);
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final signed = client.auth.currentUser != null;
    final choices = catalog?.plans
            .where((plan) => eligible(state, catalog, plan))
            .toList() ??
        [];
    return Scaffold(
        appBar: AppBar(title: const Text('Grace Connect · License lab')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          const Text('INTERNAL TEST ONLY',
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: Colors.deepOrange)),
          const SizedBox(height: 12),
          Text(
              'Google Play account\n$tester\nUse a dedicated device with this license tester only. Never select a real payment method.'),
          const Divider(height: 32),
          if (!signed) ...[
            const Text(
                'Sign in with the verified Grace Connect developer account for Bull Bay NTCOG. Never enter your Google password here.'),
            TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration:
                    const InputDecoration(labelText: 'Grace Connect email')),
            TextField(
                controller: password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration:
                    const InputDecoration(labelText: 'Grace Connect password')),
            FilledButton(
                onPressed: busy
                    ? null
                    : () => work(() async {
                          await client.auth.signInWithPassword(
                              email: email.text.trim(),
                              password: password.text);
                          password.clear();
                          await refresh();
                        }),
                child: const Text('Open test session'))
          ] else ...[
            Text('Bull Bay NTCOG · 0–50 members',
                style: Theme.of(context).textTheme.titleMedium),
            if (state['permitted'] == true) ...[
              Text(
                  'Existing church access: ${state["liveStatus"]}\nTest only: ${state["state"] ?? "No order"}\nAcknowledged: ${state["acknowledged"] == true ? "Yes" : "Awaiting evidence"}\nFree trial confirmed: ${state["trialPhase"] ?? "Awaiting evidence"}\nTest access: ${state["entitled"] == true ? "Active" : "Inactive"}\nAuto-renew: ${state["autoRenews"] ?? "—"}\nExpiry: ${state["expiresAt"] ?? "—"}'),
              if (choices.isEmpty)
                const Text(
                    'No new eligible free trial available. Check existing orders or restore.'),
              if (choices.isNotEmpty)
                CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: confirmed,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => confirmed = v == true),
                    title: const Text(
                        'I verified license testing in Play Console. I will cancel unless Google shows a test card.')),
              for (final plan in choices)
                FilledButton(
                    onPressed: busy || !confirmed
                        ? null
                        : () => work(() => purchase(plan)),
                    child:
                        Text('Check ${plan.basePlanId} trial · ${plan.price}')),
              OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => work(() async {
                            await status();
                            notice = await billing.restore();
                            await refresh();
                          }),
                  child: const Text('Restore test purchase')),
              TextButton(
                  onPressed: busy ? null : GooglePlayChurchBilling.manage,
                  child: const Text('Manage in Google Play')),
            ],
            OutlinedButton(
                onPressed: busy ? null : () => work(refresh),
                child: const Text('Refresh evidence')),
            TextButton(
                onPressed: busy
                    ? null
                    : () => work(() async {
                          state = {};
                          catalog = null;
                          await client.auth.signOut(scope: SignOutScope.local);
                        }),
                child: const Text('Sign out')),
          ],
          if (busy) const LinearProgressIndicator(),
          if (notice.isNotEmpty)
            Semantics(liveRegion: true, child: Text(notice)),
        ])));
  }
}
