import 'package:grace_connect/tutorial/tutorial_anchor.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../providers/user_role_provider.dart';
import '../../../services/notification_service.dart';
import '../../../widgets/app_bottom_menu.dart';
import '../../../widgets/inbox_icon_button.dart';
import '../../../widgets/grace_brand_mark.dart';
import '../../../widgets/main_tab_scope.dart';

class DashboardScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? fab;
  final bool showBrandMark;
  final bool showInbox;

  const DashboardScaffold({
    super.key,
    required this.title,
    required this.children,
    this.fab,
    this.showBrandMark = false,
    this.showInbox = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final userProfile = Provider.of<UserRoleProvider>(context).userProfile;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Row(
          children: [
            if (showBrandMark) ...[
              const GraceBrandMark(),
              const SizedBox(width: 9),
            ],
            Flexible(
              child: Text(
                title,
                style: GoogleFonts.outfit(fontWeight: FontWeight.w700),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ).tutorial('dashboard.welcome'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        automaticallyImplyLeading: false,
        actions: [
          if (showInbox) const InboxIconButton(),
          StreamBuilder<int>(
            stream: userProfile == null
                ? const Stream<int>.empty()
                : NotificationService().watchUnreadCount(userProfile.uid),
            builder: (context, snapshot) {
              final unreadCount = snapshot.data ?? 0;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    tooltip: 'Notifications',
                    icon: const Icon(Icons.notifications_outlined),
                    onPressed: () {
                      Navigator.pushNamed(context, '/notifications');
                    },
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.error,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        constraints: const BoxConstraints(minWidth: 18),
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: theme.colorScheme.onError,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 9),
            child: IconButton(
              tooltip: 'Profile',
              onPressed: () => Navigator.pushNamed(context, '/profile'),
              icon: CircleAvatar(
                radius: 15,
                backgroundColor: theme.colorScheme.secondaryContainer,
                foregroundColor: theme.colorScheme.onSecondaryContainer,
                foregroundImage: (userProfile?.photoUrl.isNotEmpty ?? false)
                    ? NetworkImage(userProfile!.photoUrl)
                    : null,
                child: (userProfile?.fullName.trim().isNotEmpty ?? false)
                    ? Text(
                        userProfile!.fullName
                            .trim()
                            .split(RegExp(r'\s+'))
                            .take(2)
                            .map((name) => name.characters.first.toUpperCase())
                            .join(),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : const Icon(Icons.person_outline, size: 18),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: fab,
      bottomNavigationBar:
          MainTabScope.isInTabShell(context) ? null : const AppBottomMenu(),
    );
  }
}
