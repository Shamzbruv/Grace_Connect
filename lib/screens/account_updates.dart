import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/notification_service.dart';

final checkPlayRelease = PlayReleaseChecker().check;

class PlayReleaseChecker {
  PlayReleaseChecker(
      {NotificationService? notifications, DateTime Function()? clock})
      : _notifications = notifications,
        _clock = clock ?? DateTime.now;

  final NotificationService? _notifications;
  final DateTime Function() _clock;
  DateTime? _lastCheck;
  bool _checking = false;

  // Google Play evaluates track, country and staged rollout eligibility.
  Future<void> check() async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        _checking) {
      return;
    }
    final now = _clock();
    if (_lastCheck != null && now.difference(_lastCheck!).inMinutes < 30) {
      return;
    }
    _checking = true;
    try {
      final info = await InAppUpdate.checkForUpdate()
          .timeout(const Duration(seconds: 15));
      _lastCheck = now;
      final build = info.availableVersionCode;
      if (build == null ||
          info.updateAvailability != UpdateAvailability.updateAvailable) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      const key = 'gc_play_reminder_build';
      if ((prefs.getInt(key) ?? 0) >= build) return;
      final navigator = NotificationService.navigatorKey.currentState;
      if (navigator == null || !navigator.mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(navigator.context);
      if (messenger == null) return;
      messenger.showSnackBar(SnackBar(
        content: const Text('A Grace Connect update is ready on Google Play.'),
        action: SnackBarAction(
            label: 'Review',
            onPressed: () {
              if (navigator.mounted) navigator.pushNamed('/app-update');
            }),
      ));
      await prefs.setInt(key, build);
      final service = _notifications ?? NotificationService();
      if (await service.hasPushPermission()) {
        await service.showUpdateReminder(build.toString());
      }
    } catch (_) {
      // Offline, sideloaded and non-Play installations can continue normally.
    } finally {
      _checking = false;
    }
  }
}

class PlayUpdateScreen extends StatefulWidget {
  const PlayUpdateScreen({super.key});
  @override
  State<PlayUpdateScreen> createState() => _PlayUpdateScreenState();
}

class _PlayUpdateScreenState extends State<PlayUpdateScreen> {
  bool busy = false;
  bool ready = false;
  String message = 'Check for the latest version available to this device.';

  Future<void> update() async {
    setState(() => busy = true);
    try {
      if (ready) {
        await InAppUpdate.completeFlexibleUpdate();
        return;
      }
      final info = await InAppUpdate.checkForUpdate()
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (info.updateAvailability == UpdateAvailability.unknown) {
        message = 'Could not check Google Play. Try again later.';
        return;
      }
      if (info.installStatus == InstallStatus.downloaded) {
        ready = true;
      } else if (info.updateAvailability !=
          UpdateAvailability.updateAvailable) {
        message = 'Google Play has no newer version for this device right now.';
        return;
      } else if (info.flexibleUpdateAllowed) {
        setState(() => message = 'Follow Google Play to download your update.');
        final result = await InAppUpdate.startFlexibleUpdate();
        ready = result == AppUpdateResult.success;
      } else {
        await openStore();
        return;
      }
      message = ready
          ? 'Download complete. Restart when convenient.'
          : 'Update paused. You can try again later.';
    } catch (_) {
      message = 'Open the Play Store to check for an update.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> openStore() async {
    try {
      final package = await PackageInfo.fromPlatform();
      if (await launchUrl(
          Uri.https('play.google.com', '/store/apps/details',
              {'id': package.packageName}),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {}
    if (mounted) {
      setState(() => message = 'Search for Grace Connect in Google Play.');
    }
  }

  @override
  Widget build(BuildContext context) => !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS
      ? Scaffold(
          appBar: AppBar(title: const Text('Update Grace Connect')),
          body: const SafeArea(
              child: SingleChildScrollView(
                  padding: EdgeInsets.all(24),
                  child: Text(
                      'Open the App Store, tap your profile and check for Grace Connect updates. For beta builds, check TestFlight.'))),
        )
      : Scaffold(
          appBar: AppBar(title: const Text('Update Grace Connect')),
          body: ListView(padding: const EdgeInsets.all(24), children: [
            Text(message),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: busy ? null : update,
                child:
                    Text(ready ? 'Restart and install' : 'Check for update')),
            TextButton(
                onPressed: openStore, child: const Text('Open Google Play')),
            const Text(
                'To keep Grace Connect updated, open its Play Store page and enable auto-update from the menu.'),
          ]),
        );
}

abstract interface class PolicyInbox {
  String? get account;
  Future<List<Map<String, dynamic>>> load();
  Future<bool> open(Uri url);
  Future<void> record(String id, bool acknowledge);
}

class _SupabasePolicyInbox implements PolicyInbox {
  _SupabasePolicyInbox(this.client);
  final SupabaseClient client;
  @override
  String? get account => client.auth.currentUser?.id;

  @override
  Future<List<Map<String, dynamic>>> load() async {
    final response = await client.rpc('gc_my_policies');
    return List<Map<String, dynamic>>.from(response as List);
  }

  @override
  Future<bool> open(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  @override
  Future<void> record(String id, bool acknowledge) async {
    await client
        .rpc('gc_read_policy', params: {'p_id': id, 'p_ack': acknowledge});
  }
}

class PolicyUpdates extends StatefulWidget {
  const PolicyUpdates({super.key, this.inbox});
  final PolicyInbox? inbox;
  @override
  State<PolicyUpdates> createState() => _PolicyUpdatesState();
}

class _PolicyUpdatesState extends State<PolicyUpdates> {
  late final inbox =
      widget.inbox ?? _SupabasePolicyInbox(Supabase.instance.client);
  late final String? account = inbox.account;
  final opened = <String>{};
  List<Map<String, dynamic>>? notices;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    reload();
  }

  bool get sameAccount => account != null && account == inbox.account;

  Future<void> reload() async {
    try {
      final response = await inbox.load();
      if (!mounted || !sameAccount) return;
      setState(() {
        notices = response;
        error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not load policies. Please retry.');
      }
    }
  }

  Future<void> record(Map<String, dynamic> doc, bool ack) async {
    if (!sameAccount || busy) return;
    setState(() => busy = true);
    try {
      final id = doc['id'] as String;
      if (!ack) {
        final path = doc['path'] as String;
        if (!RegExp(r'^[a-z0-9-]+[.]html$').hasMatch(path)) {
          throw const FormatException();
        }
        if (!await inbox.open(Uri.https('graceconnect.love', '/$path'))) {
          throw StateError('Unavailable');
        }
      }
      if (!mounted || !sameAccount) return;
      await inbox.record(id, ack);
      if (!mounted || !sameAccount) return;
      opened.add(id);
      await reload();
    } catch (_) {
      if (mounted) {
        setState(() =>
            error = 'Could not complete this action. Refresh and try again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Policy updates'), actions: [
          IconButton(
              onPressed: busy ? null : reload,
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh')
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (error != null) Text(error!),
          if (!sameAccount)
            const Text('Sign in again to see your policy updates.'),
          if (sameAccount && notices == null && error == null)
            const LinearProgressIndicator(),
          if (notices?.isEmpty == true) const Text('No policy notices yet.'),
          if (sameAccount)
            for (final doc in notices ?? <Map<String, dynamic>>[])
              Card(
                  child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc['title'],
                          style: Theme.of(context).textTheme.titleMedium),
                      Text("Version ${doc['version']}"),
                      const SizedBox(height: 12),
                      Text(doc['summary']),
                      if (doc['current'] == true)
                        TextButton(
                            onPressed: busy ? null : () => record(doc, false),
                            child: const Text('Read full document'))
                      else
                        const Text('Archived version'),
                      if (doc['ack'] != null)
                        const Text('Acknowledged')
                      else if (doc['current'] == true)
                        FilledButton(
                            onPressed: busy || !opened.contains(doc['id'])
                                ? null
                                : () => record(doc, true),
                            child: const Text('I have read this version')),
                    ]),
              )),
        ]),
      );
}
