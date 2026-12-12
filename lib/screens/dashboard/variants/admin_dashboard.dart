import 'package:grace_connect/tutorial/tutorial_anchor.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../../models/church_model.dart';
import '../../../models/church_stats.dart';
import '../../../providers/user_role_provider.dart';
import '../../../services/church_service.dart';
import '../../../services/church_stats_service.dart';
import '../../../theme/app_theme.dart';
import '../../admin/member_management_screen.dart';
import '../widgets/dashboard_scaffold.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  (String, String, bool)? _identity;
  Future<ChurchStats>? _stats;
  Future<Church?>? _church;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<UserRoleProvider>().userProfile;
    final churchId = profile?.churchId.trim() ?? '';
    final canLoad = churchId.isNotEmpty &&
        profile?.capabilities.canManageMembersBasic == true;
    final identity = (profile?.uid ?? '', churchId, canLoad);
    if (_identity == identity) return;
    _identity = identity;
    _stats = canLoad ? ChurchStatsService().getStats(churchId) : null;
    _church = canLoad ? ChurchService().getChurch(churchId) : null;
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<UserRoleProvider>().userProfile;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!user.capabilities.canManageMembersBasic) {
      return const Scaffold(
        body: Center(child: Text('You do not have access to admin tools.')),
      );
    }

    final theme = AppTheme.darkTheme;
    final colors = theme.colorScheme;

    return Theme(
      data: theme,
      child: DashboardScaffold(
        title: 'Church Admin',
        children: [
          FutureBuilder<Church?>(
            key: ValueKey(('church', _identity)),
            future: _church,
            builder: (context, snapshot) {
              final name = snapshot.data?.name.trim() ?? '';
              if (name.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  name.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.secondary,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
            },
          ),
          Text(
            'Church overview',
            style: GoogleFonts.lora(
              fontSize: 32,
              fontWeight: FontWeight.w500,
              letterSpacing: -1.2,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 13),
          FutureBuilder<ChurchStats>(
            key: ValueKey(('stats', _identity)),
            future: _stats,
            builder: (context, snapshot) {
              final stats = snapshot.data;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const LinearProgressIndicator(),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth < 300 ||
                              MediaQuery.textScalerOf(context).scale(12) > 16
                          ? 1
                          : 3;
                      const gap = 7.0;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final (label, icon, value) in [
                            (
                              'Members',
                              Icons.people_outline,
                              stats?.activeMembers
                            ),
                            (
                              'Attendance this week',
                              Icons.fact_check_outlined,
                              stats?.attendanceThisWeek
                            ),
                            (
                              'Ministries',
                              Icons.groups_outlined,
                              stats?.ministryCount
                            ),
                          ])
                            SizedBox(
                              width:
                                  (constraints.maxWidth - (columns - 1) * gap) /
                                      columns,
                              child: _Metric(
                                  label: label, icon: icon, value: value),
                            ),
                        ],
                      );
                    },
                  ),
                  if (snapshot.hasError)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Church statistics are temporarily unavailable.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          _AdminSection(
            title: 'Needs attention',
            children: [
              if (user.canManageRoles)
                const _AdminTile(
                  title: 'Membership requests',
                  icon: Icons.person_add_alt_1_outlined,
                  route: '/membership_requests',
                ),
              const _AdminTile(
                title: 'Attendance alerts',
                icon: Icons.fact_check_outlined,
                route: '/attendance_insights',
              ),
              const _AdminTile(
                title: 'Prayer requests',
                icon: Icons.volunteer_activism_outlined,
                route: '/prayers',
              ),
              const _AdminTile(
                title: 'Counseling cases',
                icon: Icons.favorite_border,
                route: '/counseling',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _AdminSection(
            title: 'Manage church',
            children: [
              Builder(
                builder: (context) => ListTile(
                  title: const Text('Member management'),
                  leading: const Icon(Icons.manage_accounts_outlined),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const MemberManagementScreen(),
                    ),
                  ),
                ),
              ).tutorial('dashboard.actions'),
              if (user.capabilities.canManageSchedules)
                const _AdminTile(
                  title: 'Service schedules',
                  icon: Icons.event_available_outlined,
                  route: '/schedule_management',
                ),
              const _AdminTile(
                title: 'Create announcement',
                icon: Icons.campaign_outlined,
                route: '/announcements',
              ),
              if (user.canManageRoles) ...[
                const _AdminTile(
                  title: 'Role assignments',
                  icon: Icons.security_outlined,
                  route: '/role_management',
                ),
                const _AdminTile(
                  title: 'Ministries',
                  icon: Icons.groups_outlined,
                  route: '/ministries',
                ),
              ],
              if (user.canViewFinance)
                const _AdminTile(
                  title: 'Finance overview',
                  icon: Icons.account_balance_wallet_outlined,
                  route: '/finance',
                ),
              const _AdminTile(
                title: 'Daily Word',
                icon: Icons.wb_sunny_outlined,
                route: '/admin/daily_word',
              ).tutorial('dashboard.word'),
              const _AdminTile(
                title: 'Daily Bible Quiz',
                icon: Icons.quiz_outlined,
                route: '/admin/daily_quiz',
              ),
              const _AdminTile(
                title: 'Live stream settings',
                icon: Icons.live_tv_outlined,
                route: '/admin/live_stream',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.icon, this.value});

  final String label;
  final IconData icon;
  final int? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 17, color: theme.colorScheme.secondary),
            const SizedBox(height: 3),
            Text(
              value == null ? '—' : value.toString(),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(label, style: theme.textTheme.labelSmall),
          ],
        ),
      ),
    );
  }
}

class _AdminSection extends StatelessWidget {
  const _AdminSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style:
              theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < children.length; index++) ...[
                if (index > 0)
                  const Divider(height: 1, indent: 14, endIndent: 14),
                children[index],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _AdminTile extends StatelessWidget {
  const _AdminTile({
    required this.title,
    required this.icon,
    required this.route,
  });

  final String title;
  final IconData icon;
  final String route;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.secondary),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.pushNamed(context, route),
    );
  }
}
