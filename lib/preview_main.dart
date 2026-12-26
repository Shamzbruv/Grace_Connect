// Run only with --target=lib/preview_main.dart --dart-define=GRACE_PREVIEW=true.
// This entry point never initializes Firebase, Supabase or Play Billing.
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'models/bible_data.dart';
import 'models/church_subscription_management.dart';
import 'screens/subscription/apple_access.dart';
import 'screens/account_updates.dart';
import 'services/google_play_church_billing.dart';
import 'models/event_model.dart';
import 'models/reel.dart';
import 'preview_mode.dart';
import 'providers/user_role_provider.dart';
import 'screens/bible/bible_reader_screen.dart';
import 'screens/dashboard/variants/member_dashboard.dart';
import 'screens/events/events_screen.dart';
import 'screens/main/main_tabs_screen.dart';
import 'screens/settings/bible_settings_screen.dart';
import 'screens/settings/widget_studio.dart';
import 'screens/subscription/google_play_subscription_panel.dart';
import 'services/daily_grace_service.dart';
import 'theme/app_theme.dart';
import 'tutorial/tutorial_preview.dart';
import 'widgets/daily_grace_card.dart';
import 'widgets/menu_motion.dart';

void main() {
  if (!isLocalPreview) {
    throw StateError('Enable GRACE_PREVIEW for this target.');
  }
  runApp(ChangeNotifierProvider(
      create: (_) => UserRoleProvider(), child: const Review()));
}

class _DragBehavior extends MaterialScrollBehavior {
  const _DragBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices =>
      {...super.dragDevices, PointerDeviceKind.mouse};
}

class Review extends StatefulWidget {
  const Review({super.key});
  @override
  State<Review> createState() => _ReviewState();
}

class _ReviewState extends State<Review> {
  bool dark = false, reduced = false;
  bool get apple => Uri.base.queryParameters['device'] != 'android';
  double scale = 1, width = 840;
  late final lightTheme = AppTheme.lightTheme;
  late final darkTheme = AppTheme.darkTheme;
  final navigator = GlobalKey<NavigatorState>();
  static final sizes = <double, String>{
    320.0: 'Compact',
    390.0: 'iPhone',
    430.0: 'Large',
    676.0: 'Fold',
    840.0: 'iPad'
  };
  @override
  void initState() {
    super.initState();
    if (kIsWeb && apple) {
      width = Uri.base.queryParameters['device'] == 'ipad' ? 840 : 390;
    }
    final preferred = double.tryParse(Uri.base.queryParameters['width'] ?? '');
    if (kIsWeb && sizes.containsKey(preferred)) width = preferred!;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: apple
            ? lightTheme.copyWith(platform: TargetPlatform.iOS)
            : lightTheme,
        darkTheme: apple
            ? darkTheme.copyWith(platform: TargetPlatform.iOS)
            : darkTheme,
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        scrollBehavior: const _DragBehavior(),
        navigatorKey: navigator,
        title: 'Grace Connect · Local preview',
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return Material(
              color: const Color(0xff121b22),
              child: SafeArea(
                child: Column(children: [
                  SizedBox(
                      height: 52,
                      child: Theme(
                          data: darkTheme,
                          child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                                const SizedBox(width: 12),
                                const Text('Preview',
                                    style: TextStyle(
                                        color: Color(0xffeed7aa),
                                        fontWeight: FontWeight.w600)),
                                if (kIsWeb) ...[
                                  const SizedBox(width: 14),
                                  SizedBox(
                                      width: 106,
                                      child: TextButton.icon(
                                        style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 4)),
                                        onPressed: () {
                                          final keys = sizes.keys.toList();
                                          setState(() => width = keys[
                                              (keys.indexOf(width) + 1) %
                                                  keys.length]);
                                        },
                                        icon: const Icon(Icons.swap_horiz,
                                            size: 18),
                                        label: Text(sizes[width]!,
                                            semanticsLabel:
                                                '${sizes[width]}, ${width.toInt()} pixels. Change preview width'),
                                      )),
                                ],
                                IconButton(
                                    tooltip: 'Church access',
                                    onPressed: () => navigator.currentState
                                        ?.pushNamed('/subscription'),
                                    icon: const Icon(
                                        Icons.verified_user_outlined)),
                                IconButton(
                                    tooltip: 'Widget Studio',
                                    onPressed: () => navigator.currentState
                                        ?.pushNamed('/settings/widgets'),
                                    icon: const Icon(Icons.widgets_outlined)),
                                IconButton(
                                    tooltip: 'Light or dark',
                                    onPressed: () =>
                                        setState(() => dark = !dark),
                                    icon: Icon(dark
                                        ? Icons.light_mode_outlined
                                        : Icons.dark_mode_outlined)),
                                IconButton(
                                    tooltip:
                                        'Text size · ${(scale * 100).round()}%',
                                    onPressed: () => setState(() => scale =
                                            switch (scale) {
                                          1 => 1.35,
                                          1.35 => 2,
                                          _ => 1
                                        }),
                                    icon: const Icon(Icons.text_fields)),
                                IconButton(
                                    tooltip: 'Reduce motion',
                                    isSelected: reduced,
                                    onPressed: () =>
                                        setState(() => reduced = !reduced),
                                    selectedIcon:
                                        const Icon(Icons.pause_circle_filled),
                                    icon: const Icon(
                                        Icons.motion_photos_on_outlined)),
                                IconButton(
                                    tooltip: 'Preview library',
                                    onPressed: () => navigator.currentState
                                        ?.pushNamed('/preview'),
                                    icon: const Icon(Icons.grid_view_rounded)),
                              ])))),
                  Expanded(
                      child: Center(
                          child: ConstrainedBox(
                              constraints: BoxConstraints(
                                  maxWidth: kIsWeb ? width : double.infinity,
                                  maxHeight: kIsWeb ? 900 : double.infinity),
                              child: LayoutBuilder(
                                  builder: (context, box) => ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                          kIsWeb &&
                                                  box.maxWidth <
                                                      media.size.width
                                              ? 22
                                              : 0),
                                      child: MediaQuery(
                                          data: MediaQuery.of(context).copyWith(
                                              size: box.biggest,
                                              textScaler:
                                                  TextScaler.linear(scale),
                                              disableAnimations: reduced ||
                                                  media.disableAnimations),
                                          child: child!)))))),
                  if (kIsWeb)
                    const Padding(
                        padding: EdgeInsets.symmetric(vertical: 9),
                        child: Text(
                            '2.0.4 + 46     /     Sample data     /     Payments off',
                            style: TextStyle(
                                color: Color(0xffccd4da), fontSize: 12))),
                ]),
              ));
        },
        home: _tabs(2),
        initialRoute: kIsWeb && Uri.base.queryParameters['page'] == 'access'
            ? '/subscription'
            : kIsWeb && Uri.base.queryParameters['page'] == 'library'
                ? '/preview'
                : kIsWeb && Uri.base.queryParameters['studio'] != '0'
                    ? '/studio'
                    : '/',
        onGenerateRoute: (s) => MaterialPageRoute(
            settings: s,
            builder: (context) {
              const routes = [
                '/community',
                '/events',
                '/dashboard',
                '/bible',
                '/more'
              ];
              final index = routes.indexOf(s.name ?? '');
              if (index >= 0) return _tabs(index);
              return switch (s.name) {
                '/preview' => Scaffold(
                    appBar: AppBar(title: const Text('Preview library')),
                    body: const SingleChildScrollView(child: _Links())),
                '/settings' || '/settings/bible' => const BibleSettingsScreen(),
                '/tutorials' => const TutorialPreview(),
                '/studio' || '/settings/widgets' => const WidgetStudioScreen(),
                '/subscription' =>
                  apple ? const _AccessPreview() : const _Plans(),
                '/policy-updates' =>
                  PolicyUpdates(inbox: _SampleInbox(context)),
                '/daily_word' || '/read' => BibleReaderScreen(
                    book: BibleData.allBooks
                        .firstWhere((b) => b.name == 'Psalms'),
                    chapter: 23),
                _ => Scaffold(
                    appBar: AppBar(title: const Text('Local preview')),
                    body: const ListViewWithNotice()),
              };
            }));
  }

  Widget _tabs(int index) => MainTabsScreen(
      initialIndex: index,
      previewLinks: const _Links(),
      previewTab: (i, feed) => switch (i) {
            0 => MenuPanelReveal(
                onRevealChanged: (open) =>
                    open ? feed.showReels() : feed.showCommunity(),
                revealed: feed.value == PrimaryFeedMode.reelGrace,
                animate: true,
                background: Scaffold(
                    appBar: AppBar(title: const Text('Community'), actions: [
                      IconButton(
                          tooltip: 'Reel Grace',
                          onPressed: feed.showReels,
                          icon: const Icon(Icons.video_library_outlined))
                    ]),
                    body:
                        ListView(padding: const EdgeInsets.all(18), children: [
                      Builder(
                          builder: (context) => DailyGraceCard(
                              scripture: const DailyScripture('Psalm 23:2',
                                  'He makes me lie down in green pastures. He leads me beside still waters.'),
                              onRead: () =>
                                  Navigator.pushNamed(context, '/read'))),
                      const SizedBox(height: 16),
                      const Card(
                          child: ListTile(
                              leading: Icon(Icons.campaign_outlined),
                              title: Text('Community lunch'),
                              subtitle: Text(
                                  'Join us in the garden after Sunday worship. Everyone is welcome.'))),
                    ])),
                foreground: Material(
                    color: Colors.black,
                    child: Stack(fit: StackFit.expand, children: [
                      Image.asset('assets/worship_background.jpg',
                          fit: BoxFit.cover,
                          opacity: const AlwaysStoppedAnimation(.55)),
                      Positioned(
                          left: 12,
                          top: 12,
                          child: IconButton.filledTonal(
                              tooltip: 'Back to Feed',
                              onPressed: feed.showCommunity,
                              icon: const Icon(Icons.arrow_back))),
                      const Positioned(
                          bottom: 32,
                          left: 20,
                          right: 20,
                          child: Text('Reel Grace\nPreview image · Video off',
                              style: TextStyle(
                                  color: Colors.white, fontSize: 20))),
                    ]))),
            1 => const _Events(),
            2 => const MemberDashboard(),
            _ => null,
          });
}

class _Links extends StatelessWidget {
  const _Links();
  @override
  Widget build(BuildContext context) => Card(
          child: Column(children: [
        for (final link in const [
          ('Widget Studio', '/settings/widgets', Icons.widgets_outlined),
          ('Read Psalm 23', '/read', Icons.menu_book_outlined),
          ('Reading settings', '/settings/bible', Icons.text_fields),
          ('Tutorials', '/tutorials', Icons.school_outlined),
          (
            'Policy updates · sample notice',
            '/policy-updates',
            Icons.policy_outlined
          ),
          (
            'Church access · sample account',
            '/subscription',
            Icons.calendar_month_outlined
          ),
        ])
          ListTile(
              leading: Icon(link.$3),
              title: Text(link.$1),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushNamed(context, link.$2)),
      ]));
}

class ListViewWithNotice extends StatelessWidget {
  const ListViewWithNotice({super.key});
  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(20), children: const [
        Text(
            'This action needs a signed-in account or a connected device. Private data is unavailable here.'),
        SizedBox(height: 16),
        _Links(),
      ]);
}

class _Events extends StatefulWidget {
  const _Events();
  @override
  State<_Events> createState() => _EventsState();
}

class _EventsState extends State<_Events> {
  late DateTime start = DateUtils.dateOnly(DateTime.now())
      .subtract(Duration(days: DateTime.now().weekday - 1));
  DateTime? day;
  final going = <String>{};
  @override
  Widget build(BuildContext context) {
    final events = [
      for (final item in const [
        (2, 'An evening of prayer', '6:00 PM'),
        (6, 'Sunday worship', '10:00 AM')
      ])
        EventModel(
            id: '${start.day}-${item.$1}',
            title: item.$2,
            description: 'Sample gathering · Local RSVP only',
            date: start.add(Duration(days: item.$1)),
            time: item.$3,
            location: 'Main hall',
            churchId: 'sample',
            organizerId: 'sample')
    ];
    final visible =
        events.where((e) => day == null || DateUtils.isSameDay(e.date, day));
    return Scaffold(
        appBar: AppBar(title: const Text('Events')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          EventWeekStrip(
              start: start,
              selectedDay: day,
              events: events,
              onWeekChanged: (offset) => setState(() {
                    start = start.add(Duration(days: 7 * offset));
                    day = null;
                  }),
              onDaySelected: (v) =>
                  setState(() => day = DateUtils.isSameDay(day, v) ? null : v)),
          const SizedBox(height: 18),
          if (visible.isEmpty)
            TextButton(
                onPressed: () => setState(() => day = null),
                child: const Text('No events today · Show this week')),
          for (final e in visible)
            EventCard(
                event: e,
                viewerChurchId: 'sample',
                isRsvped: going.contains(e.id),
                canViewRsvps: false,
                canManageEvent: false,
                isRsvpBusy: false,
                isCalendarBusy: false,
                onRsvp: () => setState(() {
                      if (!going.remove(e.id)) going.add(e.id);
                    })),
        ]));
  }
}

class _Plans extends StatelessWidget {
  const _Plans();
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Subscription')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        const Text(
            'Sample prices · Eligible accounts only. Payments are disabled.'),
        GooglePlaySubscriptionPanel(
          management: ChurchSubscriptionManagement.fromMap({
            'churchId': 'preview',
            'churchName': 'Sample church',
            'memberCount': 15,
            'subscription': {'status': 'trialing', 'autoRenews': false},
          }),
          billing: _SampleBilling(context),
          onRefresh: () async {},
        ),
      ]));
}

class _SampleBilling implements GooglePlayChurchBilling {
  _SampleBilling(this.context);
  final BuildContext context;

  @override
  Future<PlayCatalog> catalog(String churchId) async => (
        productId: 'preview',
        testMode: true,
        trialBypass: true,
        periods: const ['monthly', 'quarterly', 'annual'],
        plans: [
          for (final plan in const [
            ('monthly', 'USD 5'),
            ('quarterly', 'USD 15'),
            ('annual', 'USD 60')
          ])
            (basePlanId: plan.$1, offerId: 'one-month-free', price: plan.$2)
        ]
      );

  @override
  Future<String> restore() async => 'empty';

  @override
  Future<String> subscribe(
      {required String churchId,
      required PlayCatalog catalog,
      required PlayPlan plan}) async {
    await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Preview only'),
                content: Text(
                    'One free month on the ${plan.basePlanId} plan. No checkout was started.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'))
                ]));
    return 'empty';
  }
}

class _SampleInbox implements PolicyInbox {
  _SampleInbox(this.context);
  final BuildContext context;
  bool acknowledged = false;
  @override
  String get account => 'sample';
  @override
  Future<List<Map<String, dynamic>>> load() async => [
        {
          'id': 'sample',
          'title': 'Sample privacy notice',
          'version': '1',
          'path': 'sample.html',
          'current': true,
          'summary':
              'Review this sample document before acknowledging it. This preview saves nothing to your account.',
          'ack': acknowledged ? 'local' : null
        }
      ];
  @override
  Future<bool> open(Uri url) async =>
      await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('Sample privacy notice'),
                  content: const Text(
                      'This local preview uses sample church data. Acknowledging this example only changes this screen. Closing the screen clears the acknowledgement.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Done'))
                  ])) ??
      false;
  @override
  Future<void> record(String id, bool acknowledge) async {
    if (acknowledge) acknowledged = true;
  }
}

class _AccessPreview extends StatefulWidget {
  const _AccessPreview();
  @override
  State<_AccessPreview> createState() => _AccessPreviewState();
}

class _AccessPreviewState extends State<_AccessPreview> {
  int count = 37;
  String status = 'trialing';
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Church subscription')),
      body: SafeArea(
          child: Column(children: [
        Wrap(alignment: WrapAlignment.center, children: [
          for (final state in ['trialing', 'active', 'inactive'])
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                    label: Text(state),
                    selected: status == state,
                    onSelected: (_) => setState(() => status = state))),
        ]),
        Slider(
            label: '$count members',
            min: 1,
            max: 1000,
            divisions: 999,
            value: count.toDouble(),
            onChanged: (v) => setState(() => count = v.round())),
        Expanded(
            child: AppleAccess(
                preview: true,
                management: ChurchSubscriptionManagement.fromMap({
                  'churchId': 'example',
                  'memberCount': count,
                  'churchName': 'Grace Harbour Fellowship',
                  'subscription': {'status': status, 'autoRenews': false}
                }),
                refresh: () async {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('Sample access refreshed.')));
                }))
      ])));
}
