import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../access/app_access_context.dart';
import '../../access/app_feature.dart';
import '../../models/user_profile.dart';
import '../../logic/dashboard_resolver.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_motion.dart';
import '../../providers/user_role_provider.dart';
import '../../widgets/app_bottom_menu.dart';
import '../../widgets/main_tab_scope.dart';
import '../../widgets/menu_motion.dart';
import '../bible/bible_home_screen.dart';
import '../../models/reel.dart';
import '../../services/haptic_service.dart';
import '../../services/analytics_service.dart';
import '../community/feed_hub_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../dashboard/variants/unconnected_dashboard.dart';
import '../events/events_screen.dart';
import '../../tutorial/tutorial_anchor.dart';
import '../../tutorial/tutorial_controller.dart';
import '../../tutorial/tutorial_screen_scope.dart';

class MainTabsScreen extends StatefulWidget {
  const MainTabsScreen({
    super.key,
    this.initialIndex = 2,
    this.previewTab,
    this.previewLinks,
    this.membershipLimited = false,
    this.limitedTitle,
    this.limitedMessage,
    this.showFindChurchAction = true,
  });

  final Widget? previewLinks;
  final int initialIndex;
  final Widget? Function(int index, FeedHubController feed)? previewTab;
  final bool membershipLimited;
  final String? limitedTitle;
  final String? limitedMessage;
  final bool showFindChurchAction;

  @override
  State<MainTabsScreen> createState() => _MainTabsScreenState();
}

class _MainTabsScreenState extends State<MainTabsScreen>
    with SingleTickerProviderStateMixin {
  static const List<AppFeature> _primaryFeatures = [
    AppFeature.communityRead,
    AppFeature.publicEvents,
    AppFeature.appShell,
    AppFeature.bibleReading,
    AppFeature.appShell,
  ];

  late final PageController _pageController;
  late final AnimationController _menuArrival = AnimationController(
    vsync: this,
    duration: AppMotion.travel,
    value: 1,
  );
  int? _arrivalIndex;
  double _arrivalDirection = 0;
  late int _currentIndex;
  final FeedHubController _feedHub = FeedHubController();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex.clamp(0, 4);
    // The bottom bar shows which Feed mode is active, so it has to rebuild
    // when the mode changes -- otherwise it still reads "Feed" while Reel
    // Grace is on screen.
    _feedHub.addListener(_onFeedModeChanged);
    _pageController = PageController(initialPage: _currentIndex);
    if (widget.previewTab == null) Analytics.appOpened();
    _trackTab();
  }

  @override
  void dispose() {
    _feedHub.removeListener(_onFeedModeChanged);
    _feedHub.dispose();
    _pageController.dispose();
    _menuArrival.dispose();
    super.dispose();
  }

  void _onFeedModeChanged() {
    if (mounted) setState(() {});
    if (_currentIndex == 0) _trackTab();
  }

  void _trackTab() {
    if (widget.previewTab != null) return;
    Analytics.screenViewed(_currentIndex == 0
        ? (_feedHub.value == PrimaryFeedMode.reelGrace
            ? 'reel_grace'
            : 'community_feed')
        : const [
            'community_feed',
            'events',
            'dashboard',
            'bible',
            'more'
          ][_currentIndex]);
  }

  void _setTab(int index) {
    final access = _readAccess();
    final feature = _primaryFeatures[index];
    if (access != null && !access.canUse(feature)) {
      _showUnavailableNotice(access, feature);
      return;
    }

    if (index == _currentIndex) {
      // Re-tapping Feed toggles Community Feed <-> Reel Grace. Scroll-to-top
      // still applies while the Community Feed is the one showing.
      if (index == 0) {
        if (_feedHub.value == PrimaryFeedMode.community) {
          _feedHub.toggle();
        } else {
          _feedHub.showCommunity();
        }
        HapticService.selection();
        return;
      }
      return;
    }

    final startingPage = _pageController.hasClients &&
            _pageController.position.hasViewportDimension
        ? _pageController.page ?? _currentIndex.toDouble()
        : _currentIndex.toDouble();
    final distance = index - startingPage;

    _menuArrival.value = 1;
    _selectTab(index);
    HapticService.selection();

    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(index);
    } else if (distance.abs() <= 1) {
      _pageController.animateToPage(
        index,
        duration: AppMotion.travel,
        curve: AppMotion.curve,
      );
    } else {
      // Direct jumps keep unrelated intermediate tabs out of the animation.
      _arrivalIndex = index;
      _arrivalDirection = distance.sign;
      _menuArrival.forward(from: 0);
      _pageController.jumpToPage(index);
    }
  }

  void _selectTab(int index) {
    if (index == _currentIndex) return;

    setState(() => _currentIndex = index);

    _trackTab();
  }

  Widget _withMenuMotion(int index, Widget child) => RetainedTab(
      key: ValueKey(index),
      active: _currentIndex == index,
      child: MenuPageMotion(
        controller: _pageController,
        index: index,
        arrival: _menuArrival,
        arrivalIndex: _arrivalIndex,
        arrivalDirection: _arrivalDirection,
        child: TutorialVisibility(
            visible: _currentIndex == index,
            child: widget.previewTab?.call(index, _feedHub) ?? child),
      ));

  AppAccessContext? _readAccess() {
    try {
      return context.read<AppAccessContext>();
    } catch (_) {
      return null;
    }
  }

  void _showUnavailableNotice(AppAccessContext access, AppFeature feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(access.unavailableMessageFor(feature)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppAccessContext? access;
    try {
      access = context.watch<AppAccessContext>();
    } catch (_) {
      access = null;
    }

    final roles = context.watch<UserRoleProvider>().userProfile?.roles ??
        const <String>[];
    final showAdminNavigation = _currentIndex == 2 &&
        (access == null || access.hasActiveChurchSubscription) &&
        DashboardResolver.resolve(roles) == DashboardType.admin;

    return PopScope(
      canPop: widget.previewTab != null && Navigator.canPop(context),
      onPopInvokedWithResult: (didPop, result) {
        if (context.read<TutorialController?>()?.overlayVisible == true) return;
        if (didPop || _currentIndex == 0) return;
        _setTab(0);
      },
      child: Scaffold(
        body: MainTabScope(
          inTabShell: true,
          child: PageView(
            controller: _pageController,
            pageSnapping: false,
            physics: const GracePagePhysics(parent: ClampingScrollPhysics()),
            onPageChanged: (index) {
              final currentAccess = _readAccess();
              final feature = _primaryFeatures[index];
              if (currentAccess != null && !currentAccess.canUse(feature)) {
                _pageController.jumpToPage(_currentIndex);
                _showUnavailableNotice(currentAccess, feature);
                return;
              }
              _selectTab(index);
            },
            children: [
              _withMenuMotion(
                0,
                FeedHubScreen(
                  controller: _feedHub,
                  isActive: _currentIndex == 0,
                  showFindChurchAction: widget.showFindChurchAction,
                ),
              ),
              _withMenuMotion(1, const EventsScreen(showBottomMenu: false)),
              _withMenuMotion(
                2,
                access == null || access.hasActiveChurchSubscription
                    ? const DashboardScreen()
                    : UnconnectedDashboard(access: access),
              ),
              _withMenuMotion(
                3,
                const BibleHomeScreen(
                  showBottomNavigation: false,
                  allowDailyQuiz: true,
                ),
              ),
              _withMenuMotion(
                  4,
                  TutorialScreenScope(
                      screenId: 'more',
                      child: _MoreTabScreen(
                          access: access, previewLinks: widget.previewLinks))),
            ],
          ),
        ),
        bottomNavigationBar: Theme(
          data: showAdminNavigation ? AppTheme.darkTheme : Theme.of(context),
          child: AppBottomMenu(
            selectedIndex: _currentIndex,
            feedShowsReels: _feedHub.value == PrimaryFeedMode.reelGrace,
            onDestinationSelected: _setTab,
            onDestinationLongPressed: (index) {
              if (index != 0) return;
              if (_currentIndex != 0) _setTab(0);
              _feedHub.toggle();
              HapticService.selection();
            },
            access: access,
          ),
        ),
      ),
    );
  }
}

class _MoreTabScreen extends StatelessWidget {
  final Widget? previewLinks;
  const _MoreTabScreen({
    this.previewLinks,
    required this.access,
  });

  final AppAccessContext? access;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roleProvider = context.watch<UserRoleProvider>();
    final profile = roleProvider.userProfile;
    final capabilities = profile?.capabilities;
    final canAccessCareCases = capabilities?.canManageCareCases == true ||
        capabilities?.canViewAssignedCareCases == true;
    final canManagePrayers = capabilities?.canAssignPrayers == true ||
        capabilities?.canViewSensitivePrayers == true;
    final canManageRoles = capabilities?.canManageRoles ?? false;
    final canManageSchedules = capabilities?.canManageSchedules ?? false;
    final canManageLive = capabilities?.canManageMediaUploads == true ||
        profile?.isDeveloper == true;
    final canViewAnalytics = capabilities?.canManageMembersBasic == true ||
        capabilities?.canViewFinance == true ||
        capabilities?.canApproveHighImpactEvents == true ||
        roleProvider.isDeveloper;
    final isPlainMember = _isPlainMember(profile);

    final actions = [
      if (!isPlainMember)
        const _MoreAction(
          'Member View',
          '/member_view',
          Icons.home_outlined,
          AppFeature.churchHome,
        ),
      const _MoreAction(
        'Members',
        '/members',
        Icons.people_outline,
        AppFeature.memberDirectory,
      ),
      const _MoreAction(
        'Inbox',
        '/inbox',
        Icons.inbox_outlined,
        AppFeature.directMessages,
      ),
      const _MoreAction(
        'Attendance',
        '/attendance',
        Icons.checklist_rtl_outlined,
        AppFeature.attendance,
      ),
      const _MoreAction(
        'Transfer',
        '/church_transfer',
        Icons.compare_arrows_outlined,
        AppFeature.churchTransfer,
      ),
      const _MoreAction(
        'Announcements',
        '/announcements',
        Icons.campaign_outlined,
        AppFeature.announcements,
      ),
      if (canManageSchedules)
        const _MoreAction(
          'Schedules',
          '/schedule_management',
          Icons.event_available_outlined,
          AppFeature.scheduling,
        ),
      const _MoreAction(
        'Testimonies',
        '/testimonies',
        Icons.auto_awesome_outlined,
        AppFeature.churchTestimonies,
      ),
      const _MoreAction(
        'Ministries',
        '/ministries',
        Icons.groups_outlined,
        AppFeature.ministryManagement,
      ),
      _MoreAction(
        canManagePrayers ? 'Prayer Requests' : 'Prayers',
        '/prayers',
        Icons.volunteer_activism_outlined,
        AppFeature.privatePrayerCare,
      ),
      _MoreAction(
        canAccessCareCases ? 'Care Cases' : 'Counseling',
        '/counseling',
        Icons.favorite_outline,
        AppFeature.counseling,
      ),
      const _MoreAction(
        'Live',
        '/live_streaming',
        Icons.live_tv_outlined,
        AppFeature.communityRead,
      ),
      if (canManageLive)
        const _MoreAction(
          'Manage Live',
          '/admin/live_stream',
          Icons.settings_input_antenna_outlined,
          AppFeature.liveManagement,
        ),
      if (canViewAnalytics)
        const _MoreAction(
          'Analytics',
          '/analytics',
          Icons.analytics_outlined,
          AppFeature.churchAnalytics,
        ),
      if (canManageRoles)
        const _MoreAction(
          'Roles',
          '/role_management',
          Icons.security_outlined,
          AppFeature.roleManagement,
        ),
      const _MoreAction(
        'Giving',
        '/donations',
        Icons.favorite_outline,
        AppFeature.churchFinance,
      ),
      const _MoreAction(
        'Notifications',
        '/notifications',
        Icons.notifications_outlined,
        AppFeature.notifications,
      ),
      const _MoreAction(
        'Grace Rooms',
        '/grace_rooms',
        Icons.volunteer_activism_outlined,
        AppFeature.graceRooms,
      ),
      const _MoreAction(
        'Saved',
        '/saved',
        Icons.bookmarks_outlined,
        AppFeature.savedItems,
      ),
      const _MoreAction(
        'Public Profile',
        '/public_profile',
        Icons.person_pin_circle_outlined,
        AppFeature.socialProfile,
      ),
      const _MoreAction(
        'Settings',
        '/settings',
        Icons.settings_outlined,
        AppFeature.appShell,
      ),
      const _MoreAction(
        'Profile',
        '/profile',
        Icons.person_outline,
        AppFeature.appShell,
      ),
      const _MoreAction(
        'Support',
        '/support',
        Icons.support_agent_outlined,
        AppFeature.appShell,
      ),
    ];

    const accountRoutes = {
      '/inbox',
      '/notifications',
      '/saved',
      '/public_profile',
      '/settings',
      '/profile',
      '/support',
    };
    const managementRoutes = {
      '/schedule_management',
      '/admin/live_stream',
      '/analytics',
      '/role_management',
    };
    const firstChurchRoutes = [
      '/attendance',
      '/announcements',
      '/ministries',
      '/prayers',
      '/counseling',
      '/live_streaming',
      '/grace_rooms',
      '/donations',
    ];
    final churchActions = [
      for (final route in firstChurchRoutes)
        ...actions.where((action) => action.route == route),
      ...actions.where((action) =>
          !firstChurchRoutes.contains(action.route) &&
          !accountRoutes.contains(action.route) &&
          !managementRoutes.contains(action.route)),
    ];
    final accountActions =
        actions.where((action) => accountRoutes.contains(action.route));
    final managementActions =
        actions.where((action) => managementRoutes.contains(action.route));

    return Scaffold(
      appBar: AppBar(
        title: const Text('More'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.pushNamed(context, '/settings'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                if (previewLinks != null) previewLinks!,
                if (profile != null) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    color: theme.colorScheme.secondaryContainer,
                    child: ListTile(
                      leading: CircleAvatar(
                        foregroundImage: profile.photoUrl.isNotEmpty
                            ? NetworkImage(profile.photoUrl)
                            : null,
                        backgroundColor: theme.colorScheme.onSecondaryContainer,
                        foregroundColor: theme.colorScheme.secondaryContainer,
                        child: const Icon(Icons.person_outline),
                      ),
                      title: Text(
                        profile.fullName.trim().isEmpty
                            ? 'My profile'
                            : profile.fullName,
                        style: TextStyle(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      trailing: Icon(Icons.chevron_right,
                          color: theme.colorScheme.onSecondaryContainer),
                      onTap: () => Navigator.pushNamed(context, '/profile'),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                _buildSection(context, 'Church life', churchActions)
                    .tutorial('more.features'),
                if (managementActions.isNotEmpty)
                  _buildSection(
                      context, 'Church management', managementActions),
                _buildSection(context, 'Account', accountActions),
                if (previewLinks == null)
                  ListTile(
                    leading: Icon(Icons.logout, color: theme.colorScheme.error),
                    title: Text(
                      'Sign out',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    onTap: () async {
                      await Supabase.instance.client.auth.signOut();
                      if (!context.mounted) return;
                      Navigator.of(context)
                          .pushNamedAndRemoveUntil('/login', (route) => false);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSection(
    BuildContext context,
    String title,
    Iterable<_MoreAction> actions,
  ) {
    final items = actions.toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 7),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (var index = 0; index < items.length; index++) ...[
                  if (index > 0)
                    const Divider(height: 1, indent: 12, endIndent: 12),
                  _MoreActionTile(
                    action: items[index],
                    locked:
                        access != null && !access!.canUse(items[index].feature),
                    lockedMessage:
                        access?.unavailableMessageFor(items[index].feature),
                  ).tutorial(items[index].route == '/settings'
                      ? 'more.settings'
                      : 'more.action.${items[index].route}'),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _isPlainMember(UserProfile? profile) {
    if (profile == null) return true;
    final capabilities = profile.capabilities;
    final hasElevatedAccess = capabilities.canCreateEvents ||
        capabilities.canEditEvents ||
        capabilities.canPublishAnnouncements ||
        capabilities.canModeratePosts ||
        capabilities.canManageSchedules ||
        capabilities.canAssignPrayers ||
        capabilities.canViewSensitivePrayers ||
        capabilities.canManageCareCases ||
        capabilities.canViewAssignedCareCases ||
        capabilities.canManageMembersBasic ||
        capabilities.canManageRoles ||
        capabilities.canViewFinance ||
        capabilities.canManageFinance ||
        capabilities.canManageMediaUploads ||
        capabilities.canManageServiceChecklists ||
        capabilities.canApproveHighImpactEvents ||
        profile.isDeveloper;
    if (hasElevatedAccess) return false;

    return profile.roles.every((role) {
      final normalized = role
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'_+'), '_')
          .replaceAll(RegExp(r'^_|_$'), '');
      return normalized.isEmpty || normalized == 'member';
    });
  }
}

class _MoreAction {
  const _MoreAction(this.label, this.route, this.icon, this.feature);

  final String label;
  final String route;
  final IconData icon;
  final AppFeature feature;
}

class _MoreActionTile extends StatelessWidget {
  const _MoreActionTile({
    required this.action,
    required this.locked,
    this.lockedMessage,
  });

  final _MoreAction action;
  final bool locked;
  final String? lockedMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled = locked;
    final colors = theme.colorScheme;
    final foreground =
        disabled ? colors.onSurfaceVariant : colors.onSecondaryContainer;

    return ListTile(
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: disabled
              ? colors.surfaceContainerHighest
              : colors.secondaryContainer,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(action.icon, size: 19, color: foreground),
      ),
      title: Text(
        action.label,
        style: theme.textTheme.titleSmall?.copyWith(
          color: disabled ? foreground : null,
          fontWeight: FontWeight.w700,
        ),
      ),
      trailing: Icon(
        disabled ? Icons.lock_outline : Icons.chevron_right,
        color: theme.colorScheme.onSurfaceVariant,
      ),
      onTap: disabled
          ? () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    lockedMessage ?? '${action.label} is not available yet.',
                  ),
                ),
              );
            }
          : () => Navigator.of(context).pushNamed(action.route),
    );
  }
}
