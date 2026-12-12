import 'package:grace_connect/tutorial/tutorial_controller.dart';
import 'package:grace_connect/tutorial/tutorial_anchor.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import '../../models/user_profile.dart';
import '../../providers/user_role_provider.dart';
import '../../services/attendance_service.dart';
import '../../services/notification_service.dart';
import '../../models/attendance_record.dart';
import '../../utils/church_time.dart';
import '../../widgets/ui/app_card.dart';

import '../../widgets/ui/app_loader.dart';
import 'church_location_picker_screen.dart';
import 'remote_attendance_screen.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen>
    with WidgetsBindingObserver {
  final AttendanceService _attendanceService = AttendanceService();
  String _filter = 'All';
  bool _autoCheckIn = true;
  bool _showDiagnostics = false;
  bool _isSetupLoading = false;
  bool _isPromptLoading = false;
  bool _isMarkingPresent = false;
  String? _loadedChurchId;
  String? _attendanceStreamUserId;
  Stream<List<AttendanceRecord>>? _attendanceHistoryStream;
  AttendanceSetupStatus? _setupStatus;
  AttendanceCheckInPrompt? _checkInPrompt;
  Timer? _promptRefreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAutoCheckInPreference();
    _promptRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final churchId = _loadedChurchId;
      if (churchId == null || !mounted || _isPromptLoading) return;
      unawaited(_refreshCheckInPrompt(churchId));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _promptRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final churchId = _loadedChurchId;
    if (churchId == null) return;
    if (!_isSetupLoading) unawaited(_refreshSetupStatus(churchId));
    if (!_isPromptLoading) unawaited(_refreshCheckInPrompt(churchId));
  }

  Future<void> _loadAutoCheckInPreference() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool('auto_check_in') ?? false;
    if (!mounted) return;
    setState(() => _autoCheckIn = enabled);
    if (enabled && !kIsWeb) {
      await _attendanceService.initialize();
    }
  }

  Future<void> _toggleAutoCheckIn(bool value) async {
    if (value && !kIsWeb) {
      final accepted = await _showBackgroundLocationDisclosure();
      if (!accepted) {
        // Declining used to fail completely silently -- the toggle just
        // never turned on and nothing explained why, or what it meant for
        // every future service.
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Auto-Attendance stays off. You\'ll need to open the app and tap Manual Sign-In yourself at every service.',
            ),
            duration: Duration(seconds: 5),
          ),
        );
        return;
      }
      if (!mounted) return;
      final tutorials = context.read<TutorialController?>();
      final granted = await (tutorials == null
          ? _attendanceService.requestAutoAttendancePermissions()
          : tutorials
              .during(_attendanceService.requestAutoAttendancePermissions));
      if (!granted) {
        if (!mounted) return;
        setState(() => _autoCheckIn = false);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('auto_check_in', false);
        if (!mounted) return;
        final settingsPath = defaultTargetPlatform == TargetPlatform.iOS
            ? 'Settings → Grace Connect → Location → Always'
            : 'Location settings → Grace Connect → Allow all the time';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Auto-attendance stays off until location access is set to "Always" ($settingsPath). Until then, you\'ll need to tap Manual Sign-In at every service.',
            ),
            duration: const Duration(seconds: 6),
          ),
        );
        return;
      }
    }

    setState(() => _autoCheckIn = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_check_in', value);

    if (value && !kIsWeb) {
      await _attendanceService.initialize();
    } else {
      _attendanceService.stopMonitoring();
    }

    final churchId = _loadedChurchId;
    if (churchId != null) {
      await _refreshSetupStatus(churchId);
    }
  }

  Future<bool> _showBackgroundLocationDisclosure() async {
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Let Grace Connect check you in automatically'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'So you can enjoy service without pulling out your phone: '
                'Grace Connect checks your location in the background — even '
                'while the app is closed — to detect when you\'re at church '
                'during a scheduled service, and marks you present '
                'automatically. It does not track or store where else you '
                'go; only the check-in result is saved. Turning this off '
                'removes the background location access immediately.',
              ),
              const SizedBox(height: 16),
              Text(
                isIOS ? 'On iPhone:' : 'On Android:',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              if (isIOS) ...[
                _DisclosureStep(1, 'Tap Continue below.'),
                _DisclosureStep(
                  2,
                  'When iOS asks for your location, choose '
                  '"Allow While Using App".',
                ),
                _DisclosureStep(
                  3,
                  'Open Settings → Grace Connect → Location, and change it '
                  'to "Always". iOS sometimes offers this automatically '
                  'after a few days of use instead — either way works.',
                ),
                _DisclosureStep(
                  4,
                  'On that same screen, make sure "Precise Location" is '
                  'turned on.',
                ),
              ] else ...[
                _DisclosureStep(1, 'Tap Continue below.'),
                _DisclosureStep(
                  2,
                  'Android will ask twice. First choose '
                  '"While using the app".',
                ),
                _DisclosureStep(
                  3,
                  'Android will then ask again — this time choose '
                  '"Allow all the time". This second step is required; '
                  'without it, Android won\'t detect you once the app is '
                  'closed.',
                ),
              ],
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: Colors.orange),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'If you skip this, that\'s completely fine — '
                        'you\'ll just need to open the app and tap Manual Sign-In '
                        'yourself at every single service.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _queueSetupRefresh(String churchId) {
    if (_loadedChurchId == churchId || _isSetupLoading) return;
    _loadedChurchId = churchId;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _refreshSetupStatus(churchId);
      if (mounted) await _refreshCheckInPrompt(churchId);
    });
  }

  Future<void> _refreshSetupStatus(String churchId) async {
    setState(() => _isSetupLoading = true);
    try {
      final status = await _attendanceService.getSetupStatus(churchId);
      if (mounted) setState(() => _setupStatus = status);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not check attendance setup: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSetupLoading = false);
    }
  }

  Future<void> _refreshCheckInPrompt(String churchId) async {
    setState(() => _isPromptLoading = true);
    try {
      final prompt = await _attendanceService.getCurrentCheckInPrompt(churchId);
      if (mounted) setState(() => _checkInPrompt = prompt);
    } catch (e) {
      debugPrint('Could not check active service: $e');
      if (!mounted) return;
      // A GPS timeout indoors and a genuine network outage need different
      // messages and different fixes -- showing the same "check your
      // connection" text for both sent someone with a perfectly good
      // connection off looking for a problem that did not exist. But only
      // LocationUnavailableException's message is written for a user to
      // read -- anything else (a database error, an auth hiccup) is
      // technical and falls back to the generic message instead of leaking
      // raw exception text onto the screen.
      final message = e is LocationUnavailableException
          ? e.message
          : 'Could not reach attendance right now. Tap Recheck and make sure your connection is active.';
      setState(() {
        _checkInPrompt = AttendanceCheckInPrompt(
          hasActiveService: false,
          canMarkPresent: false,
          isInsideGeofence: false,
          alreadyMarked: false,
          message: message,
        );
      });
    } finally {
      if (mounted) setState(() => _isPromptLoading = false);
    }
  }

  Future<void> _markPresentForActiveService(String churchId) async {
    setState(() => _isMarkingPresent = true);
    try {
      final result = await _attendanceService.markManualOnSitePresent(churchId);
      await _refreshCheckInPrompt(churchId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result == AttendanceSaveResult.confirmed
              ? 'Attendance confirmed. Your verified arrival time has been recorded.'
              : 'Saved on this phone. Attendance will sync when online.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not mark attendance: $e')),
      );
      await _refreshCheckInPrompt(churchId);
    } finally {
      if (mounted) setState(() => _isMarkingPresent = false);
    }
  }

  bool _canManageAttendanceSetup(UserProfile user) {
    if (user.capabilities.canManageSchedules ||
        user.capabilities.canManageMembersBasic) {
      return true;
    }

    const allowedRoles = {
      'pastor',
      'senior_pastor',
      'assistant_pastor',
      'acting_pastor',
      'admin',
      'church_admin',
      'administrator',
      'secretary',
      'church_secretary',
      'head_usher',
      'attendance_scanner',
    };

    return user.roles
        .map((role) => role
            .trim()
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'_+'), '_')
            .replaceAll(RegExp(r'^_|_$'), ''))
        .any(allowedRoles.contains);
  }

  Stream<List<AttendanceRecord>> _historyStream(String userId) {
    if (_attendanceStreamUserId != userId || _attendanceHistoryStream == null) {
      _attendanceStreamUserId = userId;
      _attendanceHistoryStream =
          _attendanceService.getAttendanceHistory(userId);
    }
    return _attendanceHistoryStream!;
  }

  @override
  Widget build(BuildContext context) {
    final user = Provider.of<UserRoleProvider>(context).user;
    if (user == null) return const AppLoader();
    _queueSetupRefresh(user.churchId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance').tutorial('attendance.overview'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (_canManageAttendanceSetup(user))
            IconButton(
              tooltip: 'Service Schedules',
              onPressed: () =>
                  Navigator.pushNamed(context, '/schedule_management'),
              icon: const Icon(Icons.event_available_outlined),
            ),
          IconButton(
            tooltip: 'Remote check-in',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const RemoteAttendanceScreen(),
              ),
            ),
            icon: const Icon(Icons.wifi_tethering),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StreamBuilder<List<AttendanceRecord>>(
        stream: _historyStream(user.uid),
        builder: (context, snapshot) => TutorialReadiness(
          ready: snapshot.connectionState != ConnectionState.waiting &&
              !snapshot.hasError,
          child: Builder(builder: (context) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const AppLoader();
            }

            if (snapshot.hasError) {
              return _buildAttendanceLoadError(context, user.churchId);
            }

            final records = snapshot.data ?? [];
            final filteredRecords = _filterRecords(records);
            final stats = _calculateStats(filteredRecords);

            return RefreshIndicator(
              onRefresh: () async {
                await _refreshSetupStatus(user.churchId);
                await _refreshCheckInPrompt(user.churchId);
              },
              child: ListView(
                padding: const EdgeInsets.all(16.0),
                children: [
                  _buildActiveServiceCard(context, user),
                  const SizedBox(height: 8),
                  Card(
                    margin: EdgeInsets.zero,
                    child: ExpansionTile(
                      leading: const Icon(Icons.location_on_outlined),
                      title: const Text('Automatic check-in'),
                      subtitle: Text(_autoCheckIn
                          ? 'Enabled on this device'
                          : 'Off on this device'),
                      shape: const Border(),
                      collapsedShape: const Border(),
                      children: [_buildGpsStatusCard(context, user)],
                    ).tutorial('attendance.tools'),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    margin: EdgeInsets.zero,
                    child: ExpansionTile(
                      leading: const Icon(Icons.bar_chart_outlined),
                      title: const Text('Attendance insights'),
                      shape: const Border(),
                      collapsedShape: const Border(),
                      childrenPadding:
                          const EdgeInsets.symmetric(horizontal: 8),
                      children: [
                        Row(
                          children: [
                            Expanded(
                                child: _buildStatCard(context, 'Present',
                                    stats['present']!, Colors.green)),
                            const SizedBox(width: 6),
                            Expanded(
                                child: _buildStatCard(context, 'Late',
                                    stats['late']!, Colors.orange)),
                            const SizedBox(width: 6),
                            Expanded(
                                child: _buildStatCard(context, 'Absent',
                                    stats['absent']!, Colors.red)),
                          ],
                        ),
                        _buildAttendanceAnalysis(
                            context, filteredRecords, stats),
                        _buildAttendanceCalendar(context, filteredRecords),
                      ],
                    ),
                  ),
                  const SizedBox(height: 17),
                  Text(
                    'Recent attendance',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 5),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: ['All', 'This Week', 'This Month', 'This Year']
                          .map((filter) {
                        final isSelected = _filter == filter;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: ChoiceChip(
                            label: Text(filter),
                            selected: isSelected,
                            onSelected: (selected) {
                              if (selected) setState(() => _filter = filter);
                            },
                            backgroundColor: Theme.of(context).cardColor,
                            selectedColor: Theme.of(context)
                                .colorScheme
                                .secondaryContainer,
                            showCheckmark: false,
                            labelStyle: TextStyle(
                              color: isSelected
                                  ? Theme.of(context)
                                      .colorScheme
                                      .onSecondaryContainer
                                  : Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.color,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (filteredRecords.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.history_toggle_off,
                              size: 48,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withValues(alpha: 0.2)),
                          const SizedBox(height: 16),
                          Text('No attendance records found.',
                              style: Theme.of(context).textTheme.bodyMedium),
                        ],
                      ),
                    )
                  else
                    ...filteredRecords.map(
                      (record) => _buildRecordCard(context, record),
                    ),
                  const SizedBox(height: 32),
                ],
              ),
            );
          }),
        ),
      ),
    ).tutorialScreen('attendance',
        ready: !_isSetupLoading && !_isPromptLoading);
  }

  Widget _buildAttendanceLoadError(BuildContext context, String churchId) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_off_outlined,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 14),
            Text(
              'Attendance could not load right now.',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Check your connection and try again. Your existing records will reappear as soon as Grace Connect reconnects.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () {
                setState(() => _attendanceHistoryStream = null);
                unawaited(_refreshSetupStatus(churchId));
                unawaited(_refreshCheckInPrompt(churchId));
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGpsStatusCard(BuildContext context, UserProfile user) {
    return StreamBuilder<bool>(
        stream: _attendanceService.isMonitoringStream,
        initialData: _attendanceService.isMonitoring,
        builder: (context, snapshot) {
          final isMonitoring = snapshot.data ?? false;
          final status = _setupStatus;
          final canManageSetup = _canManageAttendanceSetup(user);
          final blockers = status?.blockers ?? const <String>[];
          return AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.location_on,
                            color: isMonitoring ? Colors.green : Colors.grey),
                        const SizedBox(width: 8),
                        Text(
                          'Auto-Attendance',
                          style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600, fontSize: 16),
                        ),
                      ],
                    ),
                    Switch(
                      value: _autoCheckIn,
                      onChanged: _toggleAutoCheckIn,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _autoCheckIn
                      ? (blockers.isNotEmpty
                          ? blockers.first
                          : isMonitoring
                              ? 'Background detection is registered. Your attendance is confirmed when the service card says Present recorded.'
                              : _attendanceService.lastDebugStatus)
                      : 'Auto-attendance is turned off.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_isSetupLoading) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(minHeight: 2),
                ],
                if (status != null) ...[
                  const SizedBox(height: 14),
                  _buildSetupRow(
                    context,
                    label: status.requiresBackgroundLocation
                        ? 'Location allowed all the time'
                        : 'Location permission',
                    isReady: status.hasAutoAttendanceLocationPermission,
                    onFix: Geolocator.openAppSettings,
                  ),
                  if (status.preciseLocationEnabled != null)
                    _buildSetupRow(
                      context,
                      label: 'Precise location',
                      isReady: status.preciseLocationEnabled == true,
                      onFix: Geolocator.openAppSettings,
                    ),
                  _buildSetupRow(
                    context,
                    label: 'Device location services',
                    isReady: status.locationServicesEnabled,
                    onFix: Geolocator.openLocationSettings,
                  ),
                  _buildSetupRow(
                    context,
                    label: 'Church geofence',
                    isReady: status.hasChurchLocation,
                  ),
                  _buildSetupRow(
                    context,
                    label: 'Service schedule',
                    isReady: status.hasServiceSchedule,
                  ),
                  if (_autoCheckIn)
                    _buildSetupRow(
                      context,
                      label: 'Background detection registered',
                      isReady: isMonitoring,
                      onFix: () async {
                        await _attendanceService.initialize();
                        if (mounted) await _refreshSetupStatus(user.churchId);
                      },
                    ),
                  if (status.requiresBackgroundLocation &&
                      status.batteryOptimizationIgnored != null)
                    _buildSetupRow(
                      context,
                      label: 'Battery optimization allows background use',
                      isReady: status.batteryOptimizationIgnored == true,
                      onFix: () async {
                        await NotificationService()
                            .openBatteryOptimizationSettings();
                        if (context.mounted) {
                          await _refreshSetupStatus(user.churchId);
                        }
                      },
                    ),
                  if (status.activeServiceName != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Active now: ${status.activeServiceName}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Colors.green,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        await _refreshSetupStatus(user.churchId);
                        if (context.mounted) {
                          await _refreshCheckInPrompt(user.churchId);
                        }
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Recheck'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() => _showDiagnostics = !_showDiagnostics);
                      },
                      icon: const Icon(Icons.terminal),
                      label:
                          Text(_showDiagnostics ? 'Hide Details' : 'Details'),
                    ),
                    if (canManageSetup)
                      FilledButton.icon(
                        onPressed: () async {
                          final updated = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  const ChurchLocationPickerScreen(),
                            ),
                          );
                          if (updated == true && context.mounted) {
                            await _refreshSetupStatus(user.churchId);
                            await _refreshCheckInPrompt(user.churchId);
                          }
                        },
                        icon: const Icon(Icons.add_location_alt_outlined),
                        label: const Text('Pin Location'),
                      ),
                    if (canManageSetup)
                      OutlinedButton.icon(
                        onPressed: () => Navigator.pushNamed(
                            context, '/schedule_management'),
                        icon: const Icon(Icons.event_available),
                        label: const Text('Schedules'),
                      ),
                  ],
                ),
                if (_showDiagnostics) ...[
                  const Divider(height: 24),
                  Text(
                    'Diagnostics',
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: Colors.orange,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 100,
                    child: StreamBuilder<String>(
                      stream: _attendanceService.debugStatusStream,
                      initialData: _attendanceService.lastDebugStatus,
                      builder: (context, debugSnapshot) {
                        return SingleChildScrollView(
                          reverse: true,
                          child: Text(
                            debugSnapshot.data ?? 'Waiting for GPS update...',
                            style: const TextStyle(
                              fontFamily: 'Courier',
                              fontSize: 12,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!isMonitoring && _autoCheckIn)
                    TextButton(
                      onPressed: () => _attendanceService.initialize(),
                      child: const Text('Force Resume Monitoring'),
                    ),
                ],
              ],
            ),
          );
        });
  }

  Widget _buildActiveServiceCard(BuildContext context, UserProfile user) {
    final theme = Theme.of(context);
    final prompt = _checkInPrompt;
    final serviceName = prompt?.serviceName ?? 'Current Service';
    final hasActive = prompt?.hasActiveService == true;
    final pendingSync = prompt?.pendingSync == true;
    final isMarked = prompt?.alreadyMarked == true;
    final isVerified = isMarked && !pendingSync;
    final isInside = prompt?.isInsideGeofence == true;
    final canMark = hasActive && !isMarked && !_isMarkingPresent;
    final scheduledStart = prompt?.scheduledStart;
    final isEarly =
        scheduledStart != null && DateTime.now().isBefore(scheduledStart);

    final colors = theme.colorScheme;
    final verifiedColor = theme.brightness == Brightness.light
        ? const Color(0xFF235746)
        : const Color(0xFFA6D9BC);
    final verifiedSurface = theme.brightness == Brightness.light
        ? const Color(0xFFE8F0EA)
        : const Color(0xFF1F372F);
    final title = isVerified
        ? 'You’re checked in.'
        : pendingSync
            ? 'Check-in saved on this device'
            : hasActive
                ? serviceName
                : 'Check-in is closed';

    return AppCard(
      color: isVerified ? verifiedSurface : null,
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor:
                    isVerified ? verifiedColor : colors.secondaryContainer,
                foregroundColor:
                    isVerified ? verifiedSurface : colors.onSecondaryContainer,
                child: Icon(
                  isVerified
                      ? Icons.check
                      : hasActive
                          ? Icons.church_outlined
                          : Icons.event_busy_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isVerified || pendingSync)
                      Text(
                        serviceName,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: isVerified
                              ? verifiedColor
                              : colors.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    Text(
                      title,
                      style: GoogleFonts.lora(
                        fontWeight: FontWeight.w500,
                        fontSize: 21,
                        color: isVerified ? verifiedColor : colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isPromptLoading)
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (hasActive && scheduledStart != null) ...[
            Text(
              'Service starts at ${DateFormat('h:mm a').format(ChurchTime(_attendanceService.churchTimeZone).local(scheduledStart))}.',
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(height: 6),
          ],
          Text(
            hasActive
                ? (prompt?.message ??
                    'Checking active service and church location...')
                : (prompt?.message ??
                    'No recurring service is in session right now.'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (prompt != null && hasActive) ...[
            const SizedBox(height: 12),
            _buildCheckInStep(
              context,
              label: isEarly ? 'Early check-in is open' : 'Service in session',
              isComplete: true,
            ),
            _buildCheckInStep(
              context,
              label: 'Inside church radius',
              isComplete: isInside,
            ),
            const SizedBox(height: 8),
            Text(
              pendingSync
                  ? 'Attendance is saved on this phone and waiting to sync. Keep your connection available so it can be confirmed.'
                  : isVerified
                      ? 'Present recorded for today.'
                      : isInside
                          ? (isEarly
                              ? 'You are here before the service starts. Tap Early Sign-In to confirm your arrival now; no countdown is required.'
                              : _autoCheckIn && prompt.canMarkPresent != true
                                  ? 'Arrival detected; attendance is still pending. Tap Manual Sign-In now to confirm your attendance without waiting for the countdown.'
                                  : 'Location is verified. Tap Manual Sign-In to confirm your attendance now.')
                          : 'Tap Manual Sign-In to request location access and confirm you are at church.',
              style: theme.textTheme.labelMedium,
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: canMark
                      ? () => _markPresentForActiveService(user.churchId)
                      : null,
                  icon: _isMarkingPresent
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.how_to_reg_outlined),
                  label: Text(pendingSync
                      ? 'Waiting to Sync'
                      : isVerified
                          ? 'Already Present'
                          : isEarly
                              ? 'Early Sign-In'
                              : 'Manual Sign-In'),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: 'Join live or remote service',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const RemoteAttendanceScreen(),
                  ),
                ),
                icon: const Icon(Icons.wifi_tethering),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: 'Refresh',
                onPressed: _isPromptLoading
                    ? null
                    : () => _refreshCheckInPrompt(user.churchId),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCheckInStep(
    BuildContext context, {
    required String label,
    required bool isComplete,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(
            isComplete ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 18,
            color: isComplete ? Colors.green : theme.colorScheme.outline,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: isComplete
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: isComplete ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttendanceAnalysis(
    BuildContext context,
    List<AttendanceRecord> records,
    Map<String, int> stats,
  ) {
    final theme = Theme.of(context);
    final remote = records.where((record) => record.method == 'remote').length;
    final lateRecords = records
        .where(
            (record) => record.status == 'late' && record.minutesLate != null)
        .toList();
    final avgLate = lateRecords.isEmpty
        ? 0
        : (lateRecords.fold<int>(
                    0, (total, record) => total + (record.minutesLate ?? 0)) /
                lateRecords.length)
            .round();
    final attendedServices = records
        .where((record) => record.present)
        .map((record) => record.serviceName?.trim())
        .whereType<String>()
        .where((name) => name.isNotEmpty)
        .toSet()
        .take(3)
        .join(', ');

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.insights_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Attendance Analysis',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildAnalysisPill(
                  context, '${stats['present'] ?? 0}', 'present'),
              _buildAnalysisPill(context, '$remote', 'remote'),
              _buildAnalysisPill(context, '$avgLate min', 'avg late'),
              _buildAnalysisPill(
                context,
                '${stats['absent'] ?? 0}',
                'absent',
              ),
            ],
          ),
          if (attendedServices.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Services attended: $attendedServices',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAnalysisPill(BuildContext context, String value, String label) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: RichText(
        text: TextSpan(
          style: theme.textTheme.labelMedium,
          children: [
            TextSpan(
              text: value,
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w900,
              ),
            ),
            TextSpan(text: ' $label'),
          ],
        ),
      ),
    );
  }

  Widget _buildAttendanceCalendar(
    BuildContext context,
    List<AttendanceRecord> records,
  ) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final firstDay = DateTime(now.year, now.month, 1);
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final leadingSlots = firstDay.weekday % 7;
    final byDay = groupAttendanceByDay(records);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_month_outlined,
                  color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  DateFormat('MMMM yyyy').format(now),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Calendar View',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: const [
              _WeekdayLabel('S'),
              _WeekdayLabel('M'),
              _WeekdayLabel('T'),
              _WeekdayLabel('W'),
              _WeekdayLabel('T'),
              _WeekdayLabel('F'),
              _WeekdayLabel('S'),
            ],
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: leadingSlots + daysInMonth,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
            ),
            itemBuilder: (context, index) {
              if (index < leadingSlots) return const SizedBox.shrink();
              final day = index - leadingSlots + 1;
              final date = DateTime(now.year, now.month, day);
              final dayRecords = byDay[date] ?? const <AttendanceRecord>[];
              final statusColors =
                  dayRecords.map(_colorForRecord).toSet().toList();
              final hasRecords = dayRecords.isNotEmpty;
              final color = !hasRecords
                  ? theme.colorScheme.surfaceContainerHighest
                  : statusColors.length == 1
                      ? statusColors.single
                      : theme.colorScheme.primary;
              final isToday = day == now.day;

              return Tooltip(
                message: !hasRecords
                    ? 'No record'
                    : dayRecords
                        .map((record) =>
                            '${record.serviceName ?? 'Service'} - ${_labelForRecord(record)}')
                        .join('\n'),
                child: InkWell(
                  onTap: !hasRecords
                      ? null
                      : () => _showDayAttendance(context, date, dayRecords),
                  borderRadius: BorderRadius.circular(12),
                  child: Ink(
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: !hasRecords ? 0.35 : 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isToday
                            ? theme.colorScheme.primary
                            : color.withValues(alpha: !hasRecords ? 0.18 : 0.7),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$day',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: !hasRecords
                                ? theme.colorScheme.onSurfaceVariant
                                : color,
                            fontWeight:
                                !hasRecords ? FontWeight.w500 : FontWeight.w900,
                          ),
                        ),
                        if (statusColors.length > 1) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: statusColors
                                .map((statusColor) => Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      child: Container(
                                        width: 5,
                                        height: 5,
                                        decoration: BoxDecoration(
                                          color: statusColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              _buildLegend(context, Colors.green, 'Early / on time'),
              _buildLegend(context, Colors.orange, 'Late'),
              _buildLegend(context, Colors.purple, 'Remote'),
              _buildLegend(context, Colors.redAccent, 'Absent'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tap a day to see the attendance recorded for each service.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  void _showDayAttendance(
      BuildContext context, DateTime date, List<AttendanceRecord> records) {
    final ordered = List<AttendanceRecord>.of(records)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.6,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                DateFormat('EEEE, MMMM d').format(date),
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              for (final record in ordered)
                _buildRecordCard(sheetContext, record),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLegend(BuildContext context, Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }

  Widget _buildSetupRow(
    BuildContext context, {
    required String label,
    required bool isReady,
    VoidCallback? onFix,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Icon(
            isReady ? Icons.check_circle : Icons.error_outline,
            size: 18,
            color: isReady ? Colors.green : Colors.orange,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (!isReady && onFix != null)
            TextButton(
              onPressed: onFix,
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Fix'),
            ),
        ],
      ),
    );
  }

  Widget _buildStatCard(
      BuildContext context, String label, int value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).shadowColor.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          )
        ],
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
      ),
      child: Column(
        children: [
          Text(
            value.toString(),
            style: GoogleFonts.poppins(
                fontSize: 24, fontWeight: FontWeight.bold, color: color),
          ),
          Text(
            label,
            style:
                Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordCard(BuildContext context, AttendanceRecord record) {
    final isLate = record.status == 'late';
    final isRemote = record.method == 'remote';
    final isAbsent = !record.present || record.status == 'absent';
    final dateStr = DateFormat('MMM d, yyyy').format(record.attendanceDate);
    final timeStr = DateFormat('h:mm a').format(record.displayTimestamp);

    Color statusColor;
    IconData statusIcon;
    Widget statusChip;

    if (isAbsent) {
      statusColor = Colors.redAccent;
      statusIcon = Icons.event_busy_outlined;
      statusChip = Chip(
        label: const Text('Absent', style: TextStyle(fontSize: 10)),
        backgroundColor: Colors.redAccent.withValues(alpha: 0.12),
        labelStyle: const TextStyle(color: Colors.redAccent),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      );
    } else if (isRemote) {
      statusColor = Colors.purple;
      statusIcon = Icons.wifi;
      statusChip = Chip(
        label: const Text('Remote', style: TextStyle(fontSize: 10)),
        backgroundColor: Colors.purple.withValues(alpha: 0.1),
        labelStyle: const TextStyle(color: Colors.purple),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      );
    } else if (isLate) {
      statusColor = Colors.orange;
      statusIcon = Icons.access_time;
      statusChip = Chip(
        label: Text('${record.minutesLate ?? "?"} min late',
            style: const TextStyle(fontSize: 10)),
        backgroundColor: Colors.orange.withValues(alpha: 0.2),
        labelStyle: const TextStyle(color: Colors.orange),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      );
    } else {
      statusColor = Colors.green;
      statusIcon = Icons.check;
      statusChip = Chip(
        label: Text(
            record.isEarly ? '${record.minutesEarly} min early' : 'On Time',
            style: const TextStyle(fontSize: 10)),
        backgroundColor: Colors.transparent,
        shape: const StadiumBorder(side: BorderSide(color: Colors.green)),
        labelStyle: const TextStyle(color: Colors.green),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(
            statusIcon,
            color: statusColor,
            size: 20,
          ),
        ),
        title: Text(
          record.serviceName?.trim().isNotEmpty == true
              ? record.serviceName!
              : dateStr,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (record.serviceName?.trim().isNotEmpty == true) Text(dateStr),
            if (record.displayScheduledStart != null)
              Text(
                  'Service starts ${DateFormat('h:mm a').format(record.displayScheduledStart!)}'),
            Text(isAbsent
                ? 'Attendance not recorded'
                : 'Arrival recorded at $timeStr'),
            if (!isAbsent && record.displayConfirmedAt != null)
              Text(
                  'Confirmed at ${DateFormat('h:mm a').format(record.displayConfirmedAt!)}',
                  style: Theme.of(context).textTheme.bodySmall),
            if (record.serviceTimeZone != null)
              Text('${record.serviceTimeZone} · church time',
                  style: Theme.of(context).textTheme.bodySmall),
            if (isRemote && record.reasonForAbsence != null)
              Text(
                'Reason: ${record.reasonForAbsence}',
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontStyle: FontStyle.italic),
              ),
          ],
        ),
        trailing: statusChip,
      ),
    );
  }

  List<AttendanceRecord> _filterRecords(List<AttendanceRecord> records) {
    final now = DateTime.now();
    if (_filter == 'This Week') {
      final startOfWeek = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: now.weekday - 1));
      return records
          .where((r) => !r.attendanceDate.isBefore(startOfWeek))
          .toList();
    } else if (_filter == 'This Month') {
      return records
          .where((r) =>
              r.attendanceDate.month == now.month &&
              r.attendanceDate.year == now.year)
          .toList();
    } else if (_filter == 'This Year') {
      return records.where((r) => r.attendanceDate.year == now.year).toList();
    }
    return records;
  }

  Map<String, int> _calculateStats(List<AttendanceRecord> records) {
    int present = 0;
    int late = 0;
    int absent =
        0; // Absent logic usually requires knowing total possible services vs attended.
    // For now, we only count explicit 'absent' records if they exist, or just show 0 if not tracked explicitly yet.

    for (var r in records) {
      if (r.present) {
        present++;
        if (r.status == 'late') late++;
      } else {
        absent++;
      }
    }
    return {'present': present, 'late': late, 'absent': absent};
  }

  Color _colorForRecord(AttendanceRecord record) {
    if (!record.present || record.status == 'absent') return Colors.redAccent;
    if (record.method == 'remote') return Colors.purple;
    if (record.status == 'late') return Colors.orange;
    return Colors.green;
  }

  String _labelForRecord(AttendanceRecord record) {
    if (!record.present || record.status == 'absent') return 'Absent';
    if (record.method == 'remote') return 'Remote present';
    if (record.status == 'late') {
      return '${record.minutesLate ?? 0} min late';
    }
    if (record.isEarly) return '${record.minutesEarly} min early';
    return 'On time';
  }
}

class _WeekdayLabel extends StatelessWidget {
  const _WeekdayLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w800,
            ),
      ),
    );
  }
}

class _DisclosureStep extends StatelessWidget {
  const _DisclosureStep(this.number, this.text);

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                '$number',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5))),
        ],
      ),
    );
  }
}
