import '../../../preview_mode.dart';
import '../../../theme/app_motion.dart';
import 'package:grace_connect/tutorial/tutorial_anchor.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../models/church_model.dart';
import '../../../models/daily_motivation.dart';
import '../../../models/event_model.dart';
import '../../../models/service_schedule.dart';
import '../../../providers/user_role_provider.dart';
import '../../../services/church_service.dart';
import '../../../services/daily_motivation_service.dart';
import '../../../services/event_service.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/church_time.dart';
import '../widgets/dashboard_scaffold.dart';

class MemberDashboard extends StatefulWidget {
  const MemberDashboard({super.key});

  @override
  State<MemberDashboard> createState() => _MemberDashboardState();
}

class _MemberDashboardState extends State<MemberDashboard> {
  static const _shortcuts = [
    (Icons.fact_check_outlined, 'Attendance', '/attendance'),
    (Icons.campaign_outlined, 'Announcements', '/announcements'),
    (Icons.groups_outlined, 'Study Groups', '/study_groups'),
    (Icons.favorite_border, 'Giving', '/donations'),
  ];

  (String, String)? _identity;
  Future<Church?>? _church;
  Stream<List<ServiceSchedule>>? _schedules;
  Future<List<EventModel>>? _events;
  late Future<DailyMotivation?> _dailyWord;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<UserRoleProvider>().userProfile;
    final churchId = profile?.churchId.trim() ?? '';
    final identity = (profile?.uid ?? '', churchId);
    if (_identity == identity) return;
    _identity = identity;
    _dailyWord = isLocalPreview
        ? Future.value(DailyMotivation(
            id: 'sample',
            publishDate: DateTime.now(),
            createdAt: DateTime.now(),
            title: 'A quiet place to rest',
            message:
                'Take a moment today to be still. Even in the middle of a busy day, there is room for peace.',
            scriptureReference: 'Psalm 23:2',
            status: 'published',
            isPublished: true))
        : DailyMotivationService().fetchToday();
    if (churchId.isEmpty) {
      _church = null;
      _schedules = null;
      _events = null;
    } else {
      final churchService = ChurchService();
      _church = churchService.getChurch(churchId);
      _schedules = churchService.getSchedules(churchId);
      _events = EventService().fetchEvents(churchId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<UserRoleProvider>().userProfile;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final firstName = isLocalPreview
        ? "Eden"
        : profile?.fullName.trim().split(RegExp(r'\s+')).first ?? '';

    return DashboardScaffold(
      title: 'Grace Connect',
      showBrandMark: true,
      showInbox: false,
      children: [
        FutureBuilder<Church?>(
          key: ValueKey(('church', _identity)),
          future: _church,
          builder: (context, churchSnapshot) {
            final church = churchSnapshot.data;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (church != null && church.name.trim().isNotEmpty) ...[
                  Text(
                    church.name.toUpperCase(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.secondary,
                      letterSpacing: 1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                ],
                Text(
                  firstName.isEmpty ? 'Welcome home.' : 'Welcome, $firstName.',
                  style: GoogleFonts.lora(
                    fontSize: MediaQuery.sizeOf(context).width < 370 &&
                            MediaQuery.textScalerOf(context).scale(34) > 50
                        ? 26
                        : 34,
                    height: 1.12,
                    letterSpacing: -1.35,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 18),
                _buildNextService(context, church).tutorial('dashboard.church'),
              ],
            );
          },
        ),
        const SizedBox(height: 17),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(183)) {
              return Column(children: [
                for (final (icon, label, route) in _shortcuts)
                  ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(icon),
                      title: Text(label, style: theme.textTheme.labelLarge),
                      onTap: () => Navigator.pushNamed(context, route)),
              ]);
            }
            final columns = constraints.maxWidth < 300 ||
                    MediaQuery.textScalerOf(context).scale(12) > 16
                ? 2
                : 4;
            const spacing = 4.0;
            return Wrap(
              spacing: spacing,
              runSpacing: 8,
              children: [
                for (final (icon, label, route) in _shortcuts)
                  SizedBox(
                    width: (constraints.maxWidth - spacing * (columns - 1)) /
                        columns,
                    child: _Shortcut(icon: icon, label: label, route: route),
                  ),
              ],
            );
          },
        ).tutorial('dashboard.actions'),
        const SizedBox(height: 17),
        FutureBuilder<DailyMotivation?>(
          key: ValueKey(('daily-word', _identity)),
          future: _dailyWord,
          builder: (context, snapshot) {
            final item = snapshot.data;
            final title = item?.title.trim() ?? '';
            final reference = item?.scriptureReference.trim() ?? '';
            return Card(
              color: colors.secondaryContainer,
              margin: EdgeInsets.zero,
              child: InkWell(
                onTap: () => Navigator.pushNamed(context, '/daily_word'),
                child: Padding(
                  padding: const EdgeInsets.all(15),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'DAILY WORD',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSecondaryContainer,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              title.isEmpty || title == 'Daily Word'
                                  ? 'Scripture and encouragement'
                                  : title,
                              style: GoogleFonts.lora(
                                color: colors.onSecondaryContainer,
                                fontSize: 18,
                              ),
                            ),
                            if (reference.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                reference,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.onSecondaryContainer,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.arrow_forward,
                          color: colors.onSecondaryContainer),
                    ],
                  ),
                ),
              ),
            );
          },
        ).tutorial('dashboard.word'),
        if (_events != null) ...[
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Coming up',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pushNamed(context, '/events'),
                child: const Text('All events'),
              ),
            ],
          ),
          FutureBuilder<List<EventModel>>(
            key: ValueKey(('events', _identity)),
            future: _events,
            builder: (context, snapshot) {
              final now = DateTime.now();
              final upcoming = (snapshot.data ?? const <EventModel>[])
                  .where((event) => event.endDate.isAfter(now))
                  .firstOrNull;
              if (upcoming != null) return _UpcomingEvent(event: upcoming);
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              return Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  snapshot.hasError
                      ? 'Events are temporarily unavailable.'
                      : 'No upcoming events have been posted.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              );
            },
          ),
        ],
        const SizedBox(height: 9),
        Wrap(
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/testimonies'),
              icon: const Icon(Icons.auto_awesome_outlined, size: 17),
              label: const Text('Testimonies'),
            ),
            TextButton.icon(
              onPressed: () =>
                  Navigator.pushNamed(context, '/daily_bible_quiz'),
              icon: const Icon(Icons.quiz_outlined, size: 17),
              label: const Text('Bible Quiz'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNextService(BuildContext context, Church? church) {
    if (isLocalPreview) {
      return _NextServiceCard(
          title: 'Sunday worship',
          subtitle: 'Sunday · 10:00 AM',
          action: 'View events',
          onTap: () => Navigator.pushNamed(context, '/events'),
          showPhoto: true);
    }
    if (_schedules == null) {
      return _NextServiceCard(
        title: 'Join a church',
        subtitle: 'Link your profile to see your church’s next service.',
        action: 'Find Church',
        onTap: () => Navigator.pushNamed(context, '/settings'),
      );
    }

    return StreamBuilder<List<ServiceSchedule>>(
      stream: _schedules,
      builder: (context, snapshot) => TutorialReadiness(
          ready: snapshot.connectionState != ConnectionState.waiting &&
              !snapshot.hasError,
          child: Builder(builder: (context) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const _NextServiceCard(
                title: 'Loading next service…',
                subtitle: 'Checking your church schedule.',
              );
            }

            final zone = _scheduleZone(church?.timezone);
            final next = _nextService(
              snapshot.data ?? const [],
              DateTime.now(),
              zone,
            );
            if (next == null) {
              return _NextServiceCard(
                title: snapshot.hasError
                    ? 'Schedule unavailable'
                    : 'No upcoming service',
                subtitle: snapshot.hasError
                    ? 'Your church schedule could not be loaded.'
                    : 'Your church hasn’t posted a recurring service yet.',
                action: 'View Events',
                onTap: () => Navigator.pushNamed(context, '/events'),
              );
            }

            final (schedule, startsAt) = next;
            final local = zone?.local(startsAt) ?? startsAt;
            return _NextServiceCard(
              title: schedule.name.trim().isEmpty
                  ? 'Church Service'
                  : schedule.name,
              subtitle:
                  '${DateFormat('EEEE').format(local)} · ${DateFormat.jm().format(local)}',
              action: 'Watch live',
              actionIcon: Icons.play_arrow_rounded,
              onTap: () => Navigator.pushNamed(context, '/live_streaming'),
              showPhoto: true,
            );
          })),
    );
  }

  ChurchTime? _scheduleZone(String? name) {
    if (name == null || name.trim().isEmpty) return null;
    try {
      return ChurchTime(name);
    } on ArgumentError {
      return null;
    } on Exception {
      return null;
    }
  }

  (ServiceSchedule, DateTime)? _nextService(
    List<ServiceSchedule> schedules,
    DateTime now,
    ChurchTime? zone,
  ) {
    final localNow = zone?.local(now) ?? now;
    (ServiceSchedule, DateTime)? next;
    for (final schedule in schedules) {
      final parts = schedule.startTime.split(':');
      if (!schedule.attendanceEnabled || parts.length < 2) continue;
      final hour = int.tryParse(parts[0]);
      final minute = int.tryParse(parts[1]);
      if (hour == null ||
          hour < 0 ||
          hour > 23 ||
          minute == null ||
          minute < 0 ||
          minute > 59 ||
          schedule.dayOfWeek < 1 ||
          schedule.dayOfWeek > 7) {
        continue;
      }
      final days = (schedule.dayOfWeek - localNow.weekday) % 7;
      DateTime occurrence(int offset) {
        final day =
            DateTime(localNow.year, localNow.month, localNow.day + offset);
        return zone?.at(day, hour, minute) ??
            DateTime(day.year, day.month, day.day, hour, minute);
      }

      var startsAt = occurrence(days);
      if (!startsAt.isAfter(now)) startsAt = occurrence(days + 7);
      if (next == null || startsAt.isBefore(next.$2)) {
        next = (schedule, startsAt);
      }
    }
    return next;
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(
      {required this.icon, required this.label, required this.route});

  final IconData icon;
  final String label;
  final String route;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: () => Navigator.pushNamed(context, route),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: colors.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 22, color: colors.onSecondaryContainer),
            ),
            const SizedBox(height: 7),
            Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NextServiceCard extends StatelessWidget {
  const _NextServiceCard({
    required this.title,
    required this.subtitle,
    this.action,
    this.actionIcon = Icons.arrow_forward,
    this.onTap,
    this.showPhoto = false,
  });

  final String title;
  final String subtitle;
  final String? action;
  final IconData actionIcon;
  final VoidCallback? onTap;
  final bool showPhoto;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: [
          const Positioned.fill(child: ColoredBox(color: AppColors.primary)),
          if (showPhoto)
            Positioned.fill(
              child: Image.asset(
                'assets/worship_background.jpg',
                fit: BoxFit.cover,
                frameBuilder: (context, child, frame, synchronous) =>
                    synchronous
                        ? child
                        : AnimatedOpacity(
                            opacity: frame == null ? 0 : 1,
                            duration: AppMotion.duration(context),
                            child: child),
                alignment: Alignment.centerRight,
                excludeFromSemantics: true,
              ),
            ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFA10141C), Color(0x8310141C)],
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 184),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 19),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NEXT SERVICE',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: AppColors.paleGold,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    style: GoogleFonts.lora(
                      color: AppColors.surface,
                      fontSize: 28,
                      height: 1.1,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.surface,
                    ),
                  ),
                  if (action != null) ...[
                    const SizedBox(height: 11),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.paleGold,
                        foregroundColor: AppColors.primary,
                        minimumSize: const Size(0, 42),
                      ),
                      onPressed: onTap,
                      icon: Icon(actionIcon, size: 18),
                      label: Text(action!),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UpcomingEvent extends StatelessWidget {
  const _UpcomingEvent({required this.event});

  final EventModel event;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final date = event.date.toLocal();
    final meta = [
      DateFormat.jm().format(date),
      if (event.location.trim().isNotEmpty) event.location,
    ].join(' · ');

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Container(
          width: 47,
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: colors.secondaryContainer,
          ),
          child: Text(
            '${DateFormat.MMM().format(date).toUpperCase()}\n${date.day}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSecondaryContainer,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
        title: Text(event.title),
        subtitle: Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.pushNamed(context, '/events'),
      ),
    );
  }
}
