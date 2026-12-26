import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:google_maps_flutter_android/google_maps_flutter_android.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'access/app_feature.dart';
import 'providers/user_role_provider.dart';
import 'services/attendance_service.dart';
import 'services/auth_flow_service.dart';
import 'services/haptic_service.dart';
import 'services/notification_service.dart';
import 'services/supabase_resilience.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';
import 'firebase_options.dart';
import 'services/apple_private_storage.dart';
import 'providers/theme_provider.dart';
import 'theme/app_theme.dart';
import 'screens/dashboard/variants/admin_dashboard.dart';
import 'screens/admin/finance_dashboard_screen.dart';
import 'screens/admin/attendance_insights_screen.dart';
import 'screens/admin/church_applications_screen.dart';
import 'screens/admin/membership_requests_screen.dart';
import 'screens/admin/role_management_screen.dart';
import 'screens/admin/schedule_management_screen.dart';
import 'screens/admin/admin_stream_settings_screen.dart';
import 'screens/admin/daily_motivation_admin_screen.dart';
import 'screens/admin/daily_bible_quiz_admin_screen.dart';
import 'screens/notifications/notification_target_screen.dart';
import 'screens/landing/landing_page.dart';
import 'screens/login screen/login_screen.dart';
import 'screens/login screen/auth_callback_screen.dart';
import 'screens/login screen/forgot_password_screen.dart';
import 'screens/login screen/reset_password_screen.dart';
import 'screens/membership/membership_gate_screen.dart';
import 'screens/signup screen/signup_screen.dart';
import 'screens/signup screen/church_signup_screen.dart';
import 'screens/signup screen/complete_profile_screen.dart';
import 'screens/members/members_list_screen.dart';
import 'screens/attendance/church_location_picker_screen.dart';
import 'screens/attendance/attendance_screen.dart';
import 'screens/donations/donations_screen.dart';
import 'screens/prayers/prayers_screen.dart';
import 'screens/analytics/analytics_screen.dart';
import 'screens/announcements/announcements_screen.dart';
import 'screens/counseling/counseling_intro_screen.dart';
import 'screens/community/community_notification_route_screen.dart';
import 'screens/bible/daily_grace_screen.dart';
import 'services/daily_grace_service.dart';
import 'screens/community/saved_items_screen.dart';
import 'screens/dashboard/church_overview_detail_screen.dart';
import 'screens/daily_word/daily_word_screen.dart';
import 'screens/bible/bible_quiz_screen.dart';
import 'screens/live_streaming/live_streaming_screen.dart';
import 'screens/main/main_tabs_screen.dart';
import 'screens/members/member_dashboard_screen.dart';
import 'screens/dashboard/variants/member_dashboard.dart' as dashboard_variant;
import 'screens/settings/settings_home_screen.dart';
import 'screens/settings/account_settings_screen.dart';
import 'screens/settings/privacy_settings_screen.dart';
import 'screens/settings/notification_settings_screen.dart';
import 'screens/settings/attendance_settings_screen.dart';
import 'screens/settings/community_settings_screen.dart';
import 'screens/settings/bible_settings_screen.dart';
import 'screens/settings/widget_studio.dart';
import 'screens/settings/church_admin_settings_screen.dart';
import 'screens/settings/finance_settings_screen.dart';
import 'screens/settings/app_settings_screen.dart';
import 'screens/settings/feedback_screen.dart';
import 'screens/settings/legal_document_screen.dart';
import 'screens/subscription/subscription_screen.dart';
import 'screens/developer/developer_console_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/profile/profile_screen.dart';
import 'screens/profile/public_profile_screen.dart';
import 'screens/profile/edit_public_profile_screen.dart';
import 'screens/account_updates.dart';
import 'screens/profile/support_screen.dart';
import 'screens/notifications/notifications_screen.dart';
import 'screens/study_groups/study_group_list_screen.dart';
import 'screens/messages/inbox_screen.dart';
import 'screens/testimonies/testimonies_screen.dart';
import 'screens/ministries/ministries_screen.dart';
import 'screens/transfer/church_transfer_screen.dart';
import 'screens/grace_rooms/grace_rooms_home_screen.dart';
import 'screens/grace_rooms/grace_room_chat_screen.dart';
import 'services/analytics_service.dart';
import 'widgets/auth_required.dart';
import 'widgets/live_mini_player_overlay.dart';
import 'tutorial/tutorial_controller.dart';
import 'tutorial/tutorial_runtime.dart';
import 'tutorial/tutorial_service.dart';
import 'tutorial/tutorial_host.dart';
import 'tutorial/tutorial_session.dart';
import 'tutorial/tutorial_preview.dart';
import 'experience/app_experience_controller.dart';
import 'experience/app_experience_service.dart';
import 'experience/app_experience_host.dart';

/// Resolved once. Rebuilding this list would make Navigator re-attach its
/// observers on every frame that rebuilds MaterialApp.
final List<NavigatorObserver> _navigatorObservers = [
  if (Analytics.observer != null) Analytics.observer!,
  TutorialNavigationObserver(_tutorialRuntime),
];
final TutorialRuntime _tutorialRuntime = TutorialRuntime();

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (kIsWeb) return;

  WidgetsFlutterBinding.ensureInitialized();
  try {
    Firebase.app();
  } catch (_) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  await NotificationService().showDataOnlyBackgroundMessage(message);
}

const _supabaseUrl = 'https://nimgsgnkcvddomrgkawb.supabase.co';
const _supabasePublishableKey =
    'sb_publishable_-lsEclVqaNPAlO4h7z3vtw_Q8xZY3cN';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await _initializeAndroidMaps();

  // Start Firebase initialization (for Analytics/Crashlytics/Distribution)
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(
      _firebaseMessagingBackgroundHandler,
    );
  }
  await _configureCrashReporting();

  // The haptics switch was writing a preference nothing read. Load it once
  // here so feedback can fire synchronously on tap.
  await HapticService.load();

  await Supabase.initialize(
    url: _supabaseUrl,
    anonKey: _supabasePublishableKey,
    authOptions: FlutterAuthClientOptions(
      localStorage: ApplePrivateStorage.enabled
          ? ApplePrivateStorage(_supabaseUrl)
          : null,
      authFlowType: AuthFlowType.pkce,
      detectSessionInUri: true,
    ),
  );

  if (!kIsWeb) {
    await NotificationService().init();
  }

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(create: (_) => UserRoleProvider()),
        ChangeNotifierProvider(
            create: (_) => AppExperienceController(
                backend: AppExperienceService(Supabase.instance.client),
                platform: defaultTargetPlatform == TargetPlatform.iOS
                    ? 'ios'
                    : 'android')),
        ChangeNotifierProvider(
            create: (_) => TutorialController(
                service: TutorialService(Supabase.instance.client))),
        ChangeNotifierProvider<TutorialRuntime>.value(value: _tutorialRuntime),
      ],
      child: const MyApp(),
    ),
  );
}

Future<void> _initializeAndroidMaps() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    final mapsImplementation = GoogleMapsFlutterPlatform.instance;
    if (mapsImplementation is GoogleMapsFlutterAndroid) {
      await mapsImplementation.initializeWithRenderer(
        AndroidMapRenderer.latest,
      );
      await mapsImplementation.warmup();
    }
  } catch (error) {
    // The picker still provides retry and manual coordinates if a device's
    // Google Play services cannot initialize the preferred renderer.
    debugPrint('Android Maps renderer warmup skipped: $error');
  }
}

Future<void> _configureCrashReporting() async {
  if (kIsWeb) return;
  if (ApplePrivateStorage.enabled) {
    // Do not forward request bodies, URLs or Supabase error details.
    FlutterError.onError = (details) {
      unawaited(FirebaseCrashlytics.instance.recordError(
        details.exception.runtimeType.toString(),
        details.stack,
        fatal: !SupabaseResilience.isTransientNetworkError(details.exception),
      ));
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      unawaited(FirebaseCrashlytics.instance.recordError(
          error.runtimeType.toString(), stack,
          fatal: !SupabaseResilience.isTransientNetworkError(error)));
      return true;
    };
    return;
  }
  FlutterError.onError = (details) {
    if (SupabaseResilience.isTransientNetworkError(details.exception)) {
      unawaited(
        FirebaseCrashlytics.instance.recordFlutterError(
          details,
          fatal: false,
        ),
      );
      return;
    }
    unawaited(FirebaseCrashlytics.instance.recordFlutterFatalError(details));
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    if (SupabaseResilience.isTransientNetworkError(error)) {
      unawaited(
        FirebaseCrashlytics.instance.recordError(
          error,
          stack,
          fatal: false,
          reason: 'Transient network or backend availability failure',
        ),
      );
      return true;
    }
    unawaited(
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true));
    return true;
  };
  await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  StreamSubscription<AuthState>? _widgetAuthSubscription;
  Widget _protected(
    Widget child, {
    AppFeature feature = AppFeature.appShell,
  }) =>
      AuthRequired(requiredFeature: feature, child: child);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SupabaseClient? widgetClient;
    if (DailyGraceService.supportsPin) {
      try {
        widgetClient = Supabase.instance.client;
      } catch (_) {
        // Offline previews can show bundled Scripture without an Auth client.
      }
    }
    unawaited(DailyGraceService.initialize(NotificationService.navigatorKey,
        quoteApiUrl: _supabaseUrl,
        quoteApiKey: _supabasePublishableKey,
        viewerId: widgetClient?.auth.currentUser?.id ?? ''));
    if (widgetClient != null) {
      _widgetAuthSubscription = widgetClient.auth.onAuthStateChange.listen(
          (event) => unawaited(
              DailyGraceService.syncQuoteViewer(event.session?.user.id ?? '')));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => checkPlayRelease());
  }

  @override
  void dispose() {
    unawaited(_widgetAuthSubscription?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;

    unawaited(_resumeAppServices());
    unawaited(checkPlayRelease());
  }

  Future<void> _resumeAppServices() async {
    try {
      await Supabase.instance.client.auth.refreshSession();
    } catch (error) {
      debugPrint('Session refresh on resume skipped: ${error.runtimeType}');
    }

    if (!mounted) return;
    try {
      final roleProvider = context.read<UserRoleProvider>();
      await roleProvider.refreshProfile();
      if (!kIsWeb && defaultTargetPlatform != TargetPlatform.iOS) {
        await FirebaseCrashlytics.instance.setCustomKey(
          'church_id',
          roleProvider.user?.placeId ?? '',
        );
        await FirebaseCrashlytics.instance.setCustomKey(
          'is_admin',
          roleProvider.user?.isAdmin ?? false,
        );
        await FirebaseCrashlytics.instance.setCustomKey(
          'is_pastor',
          roleProvider.user?.isPastor ?? false,
        );
      }
    } catch (error) {
      debugPrint('Profile refresh on resume skipped: ${error.runtimeType}');
    }

    if (!kIsWeb) {
      try {
        await AttendanceService().initialize();
      } catch (error) {
        debugPrint('Attendance resume skipped: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return MaterialApp(
            title: 'Grace Connect',
            debugShowCheckedModeBanner: false,
            navigatorKey: NotificationService.navigatorKey,
            // Reports every pushed route as a screen view, so screen
            // tracking does not depend on remembering to instrument each
            // new screen by hand.
            navigatorObservers: _navigatorObservers,
            builder: (context, child) => TutorialSession(
                child: TutorialHost(
                    child: AppExperienceHost(
                        child: LiveMiniPlayerOverlay(
              child: child ?? const SizedBox.shrink(),
            )))),
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: themeProvider.themeMode,
            home: const AuthWrapper(),
            routes: {
              '/daily_grace': (context) => DailyGraceScreen(
                  reference:
                      ModalRoute.of(context)?.settings.arguments is String
                          ? ModalRoute.of(context)!.settings.arguments as String
                          : null),
              if (kDebugMode)
                '/tutorial-preview': (_) => const TutorialPreview(),
              '/policy-updates': (_) => _protected(const PolicyUpdates()),
              '/app-update': (_) => const PlayUpdateScreen(),
              '/login': (context) => const LoginScreen(),
              '/auth/callback': (context) => const AuthCallbackScreen(),
              '/forgot_password': (context) => const ForgotPasswordScreen(),
              '/reset_password': (context) => const ResetPasswordScreen(),
              '/signup': (context) => const SignupScreen(),
              '/church_signup': (context) => const ChurchSignupScreen(),
              '/find_church': (context) => _protected(
                    const FindChurchScreen(),
                    feature: AppFeature.publicChurchDirectory,
                  ),
              '/complete_profile': (context) =>
                  _protected(const CompleteProfileScreen()),
              '/members': (context) => _protected(
                    const MembersListScreen(),
                    feature: AppFeature.memberDirectory,
                  ),
              '/membership_requests': (context) => _protected(
                  const MembershipRequestsScreen(),
                  feature: AppFeature.roleManagement),
              '/church_applications': (context) => _protected(
                  const ChurchApplicationsScreen(),
                  feature: AppFeature.roleManagement),
              '/attendance': (context) => _protected(
                    const AttendanceScreen(),
                    feature: AppFeature.attendance,
                  ),
              '/attendance_insights': (context) => _protected(
                  const AttendanceInsightsScreen(),
                  feature: AppFeature.churchAnalytics),
              '/attendance_location': (context) => _protected(
                  const ChurchLocationPickerScreen(),
                  feature: AppFeature.attendance),
              '/donations': (context) => _protected(
                    const DonationsScreen(),
                    feature: AppFeature.churchFinance,
                  ),
              '/events': (context) => _protected(
                    const MainTabsScreen(initialIndex: 1),
                    feature: AppFeature.publicEvents,
                  ),
              '/prayers': (context) => _protected(
                    const PrayersScreen(),
                    feature: AppFeature.privatePrayerCare,
                  ),
              '/analytics': (context) => _protected(
                    const AnalyticsScreen(),
                    feature: AppFeature.churchAnalytics,
                  ),
              '/announcements': (context) => _protected(
                  const AnnouncementsScreen(),
                  feature: AppFeature.announcements),
              '/counseling': (context) => _protected(
                  const CounselingIntroScreen(),
                  feature: AppFeature.counseling),
              '/live_streaming': (context) => _protected(
                  const LiveStreamingScreen(),
                  feature: AppFeature.communityRead),
              '/admin/live_stream': (context) => _protected(
                  const AdminStreamSettingsScreen(),
                  feature: AppFeature.liveManagement),
              '/daily_word': (context) => _protected(
                    const DailyWordScreen(),
                    feature: AppFeature.dailyWord,
                  ),
              '/daily_bible_quiz': (context) => _protected(
                  const BibleQuizScreen(),
                  feature: AppFeature.bibleReading),
              '/community': (context) => _protected(
                  const MainTabsScreen(initialIndex: 0),
                  feature: AppFeature.communityRead),
              '/bible': (context) => _protected(
                  const MainTabsScreen(initialIndex: 3),
                  feature: AppFeature.bibleReading),
              '/dashboard': (context) =>
                  _protected(const MainTabsScreen(initialIndex: 2)),
              '/admin_dashboard': (context) => _protected(
                  const AdminDashboard(),
                  feature: AppFeature.churchHome),
              '/role_management': (context) => _protected(
                  const RoleManagementScreen(),
                  feature: AppFeature.roleManagement),
              '/schedule_management': (context) => _protected(
                  const ScheduleManagementScreen(),
                  feature: AppFeature.scheduling),
              '/admin/daily_word': (context) => _protected(
                  const DailyMotivationAdminScreen(),
                  feature: AppFeature.announcements),
              '/admin/daily_quiz': (context) => _protected(
                  const DailyBibleQuizAdminScreen(),
                  feature: AppFeature.announcements),
              '/finance': (context) => _protected(
                  const FinanceDashboardScreen(),
                  feature: AppFeature.churchFinance),
              '/member_dashboard': (context) => _protected(
                  const MemberDashboardScreen(),
                  feature: AppFeature.churchHome),
              '/member_view': (context) => _protected(
                  const dashboard_variant.MemberDashboard(),
                  feature: AppFeature.churchHome),
              '/settings': (context) => _protected(const SettingsHomeScreen()),
              '/settings/account': (context) =>
                  _protected(const AccountSettingsScreen()),
              '/settings/privacy': (context) =>
                  _protected(const PrivacySettingsScreen()),
              '/settings/notifications': (context) =>
                  _protected(const NotificationSettingsScreen()),
              '/notifications': (context) => _protected(
                    const NotificationsScreen(),
                    feature: AppFeature.notifications,
                  ),
              '/inbox': (context) => _protected(
                    const InboxScreen(),
                    feature: AppFeature.directMessages,
                  ),
              '/settings/attendance': (context) => _protected(
                  const AttendanceSettingsScreen(),
                  feature: AppFeature.attendance),
              '/settings/community': (context) =>
                  _protected(const CommunitySettingsScreen()),
              '/settings/bible': (context) =>
                  _protected(const BibleSettingsScreen()),
              '/settings/church_admin': (context) => _protected(
                  const ChurchAdminSettingsScreen(),
                  feature: AppFeature.roleManagement),
              '/settings/finance': (context) => _protected(
                  const FinanceSettingsScreen(),
                  feature: AppFeature.churchFinance),
              '/subscription': (context) => _protected(
                    const SubscriptionScreen(),
                    feature: AppFeature.subscriptionManagement,
                  ),
              '/widget-shortcuts': (context) =>
                  _protected(const WidgetShortcutsScreen()),
              '/settings/widgets': (context) =>
                  _protected(const WidgetStudioScreen()),
              '/settings/app_config': (context) =>
                  _protected(const AppSettingsScreen()),
              '/settings/feedback': (context) =>
                  _protected(const FeedbackScreen()),
              '/settings/terms': (context) => const LegalDocumentScreen(
                    title: 'Terms of Service',
                    documentType: LegalDocumentType.terms,
                  ),
              '/settings/privacy_policy': (context) =>
                  const LegalDocumentScreen(
                    title: 'Privacy Policy',
                    documentType: LegalDocumentType.privacy,
                  ),
              '/settings/community_guidelines': (context) =>
                  const LegalDocumentScreen(
                    title: 'Community Guidelines',
                    documentType: LegalDocumentType.communityGuidelines,
                  ),
              '/settings/age_policy': (context) => const LegalDocumentScreen(
                    title: '18+ Age Policy',
                    documentType: LegalDocumentType.agePolicy,
                  ),
              '/support': (context) => _protected(const SupportScreen()),
              '/settings/support': (context) =>
                  _protected(const SupportScreen()),
              '/developer_console': (context) =>
                  _protected(const DeveloperConsoleScreen()),
              '/profile': (context) => _protected(const ProfileScreen()),
              '/public_profile': (context) => _protected(
                    const PublicProfileScreen(),
                    feature: AppFeature.socialProfile,
                  ),
              '/edit_public_profile': (context) => _protected(
                    const EditPublicProfileScreen(),
                    feature: AppFeature.socialProfile,
                  ),
              '/saved': (context) => _protected(
                    const SavedItemsScreen(),
                    feature: AppFeature.savedItems,
                  ),
              '/grace_rooms': (context) => _protected(
                    const GraceRoomsHomeScreen(),
                    feature: AppFeature.graceRooms,
                  ),
              '/study_groups': (context) => _protected(
                  const StudyGroupListScreen(),
                  feature: AppFeature.studyGroups),
              '/testimonies': (context) => _protected(const TestimoniesScreen(),
                  feature: AppFeature.churchTestimonies),
              '/ministries': (context) => _protected(
                    const MinistriesScreen(),
                    feature: AppFeature.ministryManagement,
                  ),
              '/church_transfer': (context) => _protected(
                  const ChurchTransferScreen(),
                  feature: AppFeature.churchTransfer),
            },
            onGenerateRoute: (settings) {
              final uri = Uri.tryParse(settings.name ?? '');
              if (uri?.path == '/notification_target' ||
                  uri?.path == '/notification_detail') {
                return MaterialPageRoute(
                  settings: settings,
                  builder: (_) => _protected(NotificationTargetScreen(
                    table: uri?.path == '/notification_detail'
                        ? 'notifications'
                        : uri?.queryParameters['table'] ?? '',
                    id: uri?.queryParameters['id'] ?? '',
                  )),
                );
              }
              if (uri?.path == '/inbox') {
                return MaterialPageRoute(
                  builder: (_) => _protected(
                    InboxScreen(
                      initialTab:
                          uri?.queryParameters['tab'] == 'requests' ? 1 : 0,
                    ),
                    feature: AppFeature.directMessages,
                  ),
                );
              }
              if (uri?.path == '/daily_word') {
                return MaterialPageRoute(
                  builder: (_) => _protected(
                    DailyWordScreen(
                      motivationId: uri?.queryParameters['id'],
                      likeOnOpen:
                          settings.arguments == DailyQuoteWidgetAction.like,
                    ),
                    feature: AppFeature.dailyWord,
                  ),
                );
              }
              if (uri?.path == '/daily_bible_quiz') {
                return MaterialPageRoute(
                  builder: (_) => _protected(
                    BibleQuizScreen(
                      initialMonth: uri?.queryParameters['month'],
                      initialQuizId: uri?.queryParameters['quizId'],
                    ),
                    feature: AppFeature.bibleReading,
                  ),
                );
              }
              if (uri?.path == '/community_post') {
                return MaterialPageRoute(
                  builder: (_) => _protected(
                    CommunityNotificationRouteScreen(
                      entityTable: uri?.queryParameters['entityTable'] ?? '',
                      entityId: uri?.queryParameters['entityId'] ?? '',
                    ),
                    feature: AppFeature.communityRead,
                  ),
                );
              }
              if (uri?.path == '/church_overview_detail') {
                return MaterialPageRoute(
                  builder: (_) => _protected(
                    ChurchOverviewDetailScreen(
                      metric: uri?.queryParameters['metric'] ?? 'members',
                    ),
                    feature: AppFeature.churchHome,
                  ),
                );
              }
              if (uri?.path == '/public_profile') {
                return MaterialPageRoute(
                  builder: (_) => _protected(
                    PublicProfileScreen(userId: uri?.queryParameters['id']),
                    feature: AppFeature.socialProfile,
                  ),
                );
              }
              if (uri?.path == '/grace_rooms/room') {
                return MaterialPageRoute(
                  builder: (_) => _protected(
                    GraceRoomChatScreen(
                      roomId: uri?.queryParameters['id'] ?? '',
                    ),
                    feature: AppFeature.graceRooms,
                  ),
                );
              }
              return null;
            },
            onUnknownRoute: (settings) {
              final routeName = settings.name ?? '';
              if (AuthFlowService.isAuthCallbackRouteName(routeName)) {
                return MaterialPageRoute(
                  builder: (_) => const AuthCallbackScreen(),
                  settings: settings,
                );
              }

              return MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Page unavailable')),
                  body: const Center(
                      child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                        'This link is no longer available. Go back to continue using Grace Connect.'),
                  )),
                ),
                settings: settings,
              );
            },
          );
        },
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _splashComplete = false;
  Timer? _bootstrapTimer;
  static const Duration _minSplashDuration = Duration(seconds: 2);

  @override
  void initState() {
    super.initState();
    _bootstrapTimer = Timer(_minSplashDuration, () {
      if (mounted) {
        setState(() {
          _splashComplete = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _bootstrapTimer?.cancel();
    super.dispose();
  }

  Stream<AuthState> _safeAuthStateStream() {
    try {
      return Supabase.instance.client.auth.onAuthStateChange;
    } catch (error) {
      debugPrint(
          'Supabase not initialized; falling back to landing page: $error');
      return const Stream.empty();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_splashComplete) {
      return const SplashScreen();
    }

    if (kIsWeb && AuthFlowService.isAuthCallbackUri(Uri.base)) {
      return const AuthCallbackScreen();
    }

    // Auth state is driven ONLY by Supabase — no Firebase Auth dependency
    return StreamBuilder<AuthState>(
      stream: _safeAuthStateStream(),
      builder: (context, snapshot) {
        try {
          final supabaseUser = Supabase.instance.client.auth.currentUser;
          final authEvent = snapshot.data?.event;

          if (authEvent == AuthChangeEvent.passwordRecovery) {
            return const ResetPasswordScreen();
          }

          // Only let confirmed users through. Check the restored session
          // immediately so relaunching the app does not wait forever for a
          // fresh auth stream event.
          if (AuthFlowService.isConfirmedUser(supabaseUser)) {
            return const MembershipGate(child: MainTabsScreen());
          }

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SplashScreen();
          }

          return const LandingPage();
        } catch (error) {
          debugPrint(
              'Failed to read Supabase auth state; falling back to landing page: $error');
          return const LandingPage();
        }
      },
    );
  }
}
