import '../../preview_mode.dart';
import 'reading_style.dart';
import '../../theme/app_motion.dart';
import 'package:grace_connect/tutorial/tutorial_anchor.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/bible_data.dart';
import '../../providers/user_role_provider.dart';
import '../../services/daily_bible_quiz_service.dart';
import '../../services/daily_motivation_service.dart';
import '../../services/bible_streak_service.dart';
import 'bible_chapters_screen.dart';
import 'bible_search_delegate.dart';

class BibleBooksScreen extends StatefulWidget {
  const BibleBooksScreen({
    super.key,
    this.allowDailyQuiz = true,
  });

  final bool allowDailyQuiz;

  @override
  State<BibleBooksScreen> createState() => _BibleBooksScreenState();
}

class _BibleBooksScreenState extends State<BibleBooksScreen> {
  late Future<BibleStreakStatus> _streakFuture;
  late Future<_BibleActionAvailability> _actionAvailabilityFuture;

  @override
  void initState() {
    super.initState();
    _streakFuture = isLocalPreview
        ? Future.value(const BibleStreakStatus(count: 4, completedToday: true))
        : BibleStreakService().currentStatus();
    _actionAvailabilityFuture = _loadActionAvailability();
  }

  void _refreshStreak() {
    setState(() {
      _streakFuture = isLocalPreview
          ? Future.value(
              const BibleStreakStatus(count: 4, completedToday: true))
          : BibleStreakService().currentStatus();
      _actionAvailabilityFuture = _loadActionAvailability();
    });
  }

  Future<_BibleActionAvailability> _loadActionAvailability() async {
    if (isLocalPreview) {
      return const _BibleActionAvailability(
          dailyWord: _ActionAvailabilityItem.available(true),
          quiz: _ActionAvailabilityItem.available(true));
    }
    final results = await Future.wait<_ActionAvailabilityItem>([
      _dailyWordAvailability(),
      _quizAvailability(),
    ]);
    final acknowledged = await Future.wait<_ActionAvailabilityItem>(
      results.map((item) => item.withAcknowledgement()),
    );

    return _BibleActionAvailability(
      dailyWord: acknowledged[0],
      quiz: acknowledged[1],
    );
  }

  Future<_ActionAvailabilityItem> _dailyWordAvailability() async {
    try {
      final word = await DailyMotivationService().fetchToday();
      if (word == null) return const _ActionAvailabilityItem.available(false);
      final token = word.id.isNotEmpty
          ? word.id
          : word.publishDate.toIso8601String().substring(0, 10);
      return _ActionAvailabilityItem(
        available: true,
        ackKey: 'daily_word_ack_$token',
      );
    } catch (_) {
      return const _ActionAvailabilityItem.available(false);
    }
  }

  Future<_ActionAvailabilityItem> _quizAvailability() async {
    if (!widget.allowDailyQuiz) {
      return const _ActionAvailabilityItem.available(false);
    }
    try {
      final status = await DailyBibleQuizService().status();
      if (status['can_start'] != true) {
        return const _ActionAvailabilityItem.available(false);
      }
      final quiz = status['quiz'];
      final token =
          quiz is Map ? (quiz['id'] ?? quiz['quiz_date'] ?? '').toString() : '';
      return _ActionAvailabilityItem(
        available: true,
        ackKey: token.isEmpty ? null : 'daily_quiz_ack_$token',
      );
    } catch (_) {
      return const _ActionAvailabilityItem.available(false);
    }
  }

  Future<void> _openDailyQuiz() async {
    if (!widget.allowDailyQuiz) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Daily Bible Quiz is paused until your church subscription is active.',
          ),
        ),
      );
      return;
    }
    final availability = await _actionAvailabilityFuture;
    await availability.quiz.acknowledge();
    if (!mounted) return;
    await Navigator.pushNamed(context, '/daily_bible_quiz');
    if (!mounted) return;
    setState(() {
      _actionAvailabilityFuture = _loadActionAvailability();
    });
  }

  Future<void> _openDailyWord() async {
    final availability = await _actionAvailabilityFuture;
    await availability.dailyWord.acknowledge();
    if (!mounted) return;
    await Navigator.pushNamed(context, '/daily_word');
    if (!mounted) return;
    setState(() {
      _actionAvailabilityFuture = _loadActionAvailability();
    });
  }

  Future<void> _showStreakInfo(BibleStreakStatus status) async {
    final theme = Theme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.local_fire_department,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Text(
                  'Bible Streak',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '${status.count} day${status.count == 1 ? '' : 's'}',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 16),
            _StreakRequirementRow(
              icon: Icons.timer_outlined,
              title: 'Earn today',
              message: status.requirementText,
            ),
            const SizedBox(height: 12),
            _StreakRequirementRow(
              icon: status.completedToday
                  ? Icons.check_circle_outline
                  : Icons.calendar_today_outlined,
              title:
                  status.completedToday ? 'Completed today' : 'Keep it going',
              message: status.keepGoingText,
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Got it'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLeaderboard() async {
    if (isLocalPreview) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Rankings are private in this preview.')));
      return;
    }
    var scope = RankingScope.church;
    final hasChurch =
        (context.read<UserRoleProvider>().userProfile?.churchId ?? '')
            .trim()
            .isNotEmpty;
    if (!hasChurch) scope = RankingScope.global;
    var rankingFuture = BibleStreakService().fetchRanking(scope: scope);

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context);
          return FutureBuilder<BibleStreakRanking>(
            key: ValueKey(scope),
            future: rankingFuture,
            builder: (context, snapshot) {
              final ranking = snapshot.data;
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.emoji_events_outlined,
                            color: theme.colorScheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Bible Streak Leaderboard',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (hasChurch) ...[
                      const SizedBox(height: 12),
                      SegmentedButton<RankingScope>(
                        segments: const [
                          ButtonSegment(
                            value: RankingScope.church,
                            label: Text('My Church'),
                            icon: Icon(Icons.church_outlined),
                          ),
                          ButtonSegment(
                            value: RankingScope.global,
                            label: Text('Global'),
                            icon: Icon(Icons.public_outlined),
                          ),
                        ],
                        selected: {scope},
                        onSelectionChanged: (selection) => setSheetState(() {
                          scope = selection.first;
                          rankingFuture =
                              BibleStreakService().fetchRanking(scope: scope);
                        }),
                      ),
                    ],
                    // Where the viewer stands overall, shown even when their
                    // rank falls outside the page below.
                    if (ranking?.viewerRank != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'You are #${ranking!.viewerRank}'
                          '${ranking.totalRanked != null ? ' of ${ranking.totalRanked}' : ''}'
                          '${ranking.viewerStreak != null ? ' · ${ranking.viewerStreak} day ${ranking.viewerIsCurrent ? 'streak' : 'previous streak'}' : ''}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (snapshot.hasError)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Text(
                            'Could not load leaderboard: ${snapshot.error}'),
                      )
                    else if ((ranking?.entries ?? const []).isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        child: Text(
                          scope == RankingScope.global
                              ? 'No streaks have been recorded yet anywhere. Read for 1 minute to appear here.'
                              : 'No streaks have been recorded yet. Read for 1 minute to appear here.',
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.of(context).size.height * 0.55,
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: ranking!.entries.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final entry = ranking.entries[index];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              selected: entry.isViewer,
                              leading: CircleAvatar(
                                backgroundImage:
                                    entry.photoUrl?.isNotEmpty == true
                                        ? NetworkImage(entry.photoUrl!)
                                        : null,
                                child: entry.photoUrl?.isNotEmpty == true
                                    ? null
                                    : Text('${entry.rank ?? index + 1}'),
                              ),
                              title: Text(
                                entry.isViewer
                                    ? '${entry.userName} (you)'
                                    : entry.userName,
                                style: entry.isViewer
                                    ? const TextStyle(
                                        fontWeight: FontWeight.w800)
                                    : null,
                              ),
                              trailing: Text(
                                '${entry.streakCount} day${entry.streakCount == 1 ? '' : 's'}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: entry.isCurrent
                                  ? null
                                  : const Text(
                                      'Previous streak · read today to restart'),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  static final _books = [
    for (final testament in ['Old', 'New'])
      BibleData.allBooks.where((b) => b.testament == testament).toList(),
  ];

  @override
  Widget build(BuildContext context) {
    final style = ReadingStyle(context);
    final theme = Theme.of(context);
    final large = MediaQuery.textScalerOf(context).scale(14) > 19 ||
        MediaQuery.sizeOf(context).width < 350;
    return DefaultTabController(
        animationDuration: AppMotion.duration(context, AppMotion.travel),
        length: 2,
        child: Scaffold(
            backgroundColor: style.paper,
            body: SafeArea(
              bottom: false,
              child: Center(
                  child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: NestedScrollView(
                  headerSliverBuilder: (context, scrolled) => [
                    SliverToBoxAdapter(
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text('The Bible',
                                            style: GoogleFonts.lora(
                                                fontSize: large ? 26 : 32,
                                                letterSpacing: -1,
                                                color: style.ink,
                                                fontWeight: FontWeight.w600))
                                        .tutorial('bible.read')),
                                IconButton(
                                    tooltip: 'Bible streak leaderboard',
                                    onPressed: _showLeaderboard,
                                    icon: Icon(Icons.emoji_events_outlined,
                                        color: style.accent)),
                                FutureBuilder<BibleStreakStatus>(
                                    future: _streakFuture,
                                    builder: (context, snapshot) {
                                      final status = snapshot.data ??
                                          const BibleStreakStatus(
                                              count: 0, completedToday: false);
                                      return TextButton.icon(
                                          style: TextButton.styleFrom(
                                              foregroundColor: style.accent),
                                          onPressed: () =>
                                              _showStreakInfo(status),
                                          icon: const Icon(Icons
                                              .local_fire_department_outlined),
                                          label: Text('${status.count}',
                                              semanticsLabel:
                                                  'Bible streak, ${status.count} days'));
                                    }),
                              ]),
                              const SizedBox(height: 16),
                              Material(
                                  color: style.tile,
                                  shape: StadiumBorder(
                                      side: BorderSide(color: style.line)),
                                  clipBehavior: Clip.antiAlias,
                                  child: ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 18),
                                      minTileHeight: 50,
                                      leading: Icon(Icons.search,
                                          color: style.muted),
                                      title: Text('Search scriptures',
                                          style: theme.textTheme.bodyLarge
                                              ?.copyWith(color: style.muted)),
                                      onTap: () => showSearch(
                                          context: context,
                                          delegate:
                                              BibleSearchDelegate()))).tutorial(
                                  'bible.search'),
                              const SizedBox(height: 8),
                              FutureBuilder<_BibleActionAvailability>(
                                  future: _actionAvailabilityFuture,
                                  builder: (context, snapshot) {
                                    Widget action(String label, IconData icon,
                                            bool badge, VoidCallback onTap) =>
                                        TextButton.icon(
                                            style: TextButton.styleFrom(
                                                foregroundColor: style.accent,
                                                minimumSize:
                                                    const Size(48, 48)),
                                            onPressed: onTap,
                                            icon: _ActionBadgeIcon(
                                                icon: icon, showBadge: badge),
                                            label: Text(label));
                                    return Wrap(
                                        alignment: WrapAlignment.spaceEvenly,
                                        children: [
                                          action(
                                              'Daily Word',
                                              Icons.wb_sunny_outlined,
                                              snapshot.data?.dailyWord
                                                      .showBadge ==
                                                  true,
                                              _openDailyWord),
                                          action(
                                                  'Bible Quiz',
                                                  Icons.psychology_alt_outlined,
                                                  snapshot.data?.quiz
                                                          .showBadge ==
                                                      true,
                                                  _openDailyQuiz)
                                              .tutorial('bible.quiz',
                                                  enabled:
                                                      widget.allowDailyQuiz),
                                        ]);
                                  }),
                              const SizedBox(height: 10),
                              DecoratedBox(
                                  decoration: BoxDecoration(
                                      color: style.muted.withValues(alpha: .09),
                                      borderRadius: BorderRadius.circular(16)),
                                  child: TabBar(
                                      dividerColor: Colors.transparent,
                                      indicatorSize: TabBarIndicatorSize.tab,
                                      indicatorPadding: const EdgeInsets.all(4),
                                      labelPadding: const EdgeInsets.symmetric(
                                          horizontal: 4),
                                      indicator: BoxDecoration(
                                          color: style.tile,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border:
                                              Border.all(color: style.line)),
                                      labelColor: style.ink,
                                      unselectedLabelColor: style.muted,
                                      tabs: [
                                        for (final name in ['Old', 'New'])
                                          Tab(
                                              height: large
                                                  ? MediaQuery.textScalerOf(
                                                              context)
                                                          .scale(32) +
                                                      26
                                                  : 52,
                                              child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(
                                                      '$name${large ? '\n' : ' '}Testament',
                                                      semanticsLabel:
                                                          '$name Testament',
                                                      textAlign:
                                                          TextAlign.center)))
                                      ])),
                            ],
                          )),
                    )
                  ],
                  body: TabBarView(children: [
                    for (final books in _books) _buildBookList(books, style)
                  ]),
                ),
              )),
            )));
  }

  Widget _buildBookList(List<BibleBook> books, ReadingStyle style) {
    return RefreshIndicator(
        onRefresh: () async {
          _refreshStreak();
          await Future.wait([_streakFuture, _actionAvailabilityFuture]);
        },
        child: ListView.builder(
            key: PageStorageKey(books.first.testament),
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 28),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: books.length,
            itemBuilder: (context, i) {
              final book = books[i];
              final group = i == 0 || books[i - 1].category != book.category;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (group)
                      Padding(
                          padding: const EdgeInsets.only(top: 18, bottom: 6),
                          child: Text(book.category.toUpperCase(),
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.7,
                                      color: style.accent))),
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        minTileHeight: 64,
                        title: Text(book.name,
                            style: GoogleFonts.lora(
                                fontSize: 20,
                                fontWeight: FontWeight.w500,
                                color: style.ink)),
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
                          Text('${book.chapters}',
                              semanticsLabel: '${book.chapters} chapters',
                              style: TextStyle(color: style.muted)),
                          const SizedBox(width: 8),
                          Icon(Icons.chevron_right,
                              size: 19, color: style.muted)
                        ]),
                        onTap: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      BibleChaptersScreen(book: book)));
                          if (mounted) _refreshStreak();
                        }),
                    Divider(height: 1, color: style.line),
                  ]);
            }));
  }
}

class _StreakRequirementRow extends StatelessWidget {
  const _StreakRequirementRow({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: theme.colorScheme.primary, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BibleActionAvailability {
  const _BibleActionAvailability({
    required this.dailyWord,
    required this.quiz,
  });

  final _ActionAvailabilityItem dailyWord;
  final _ActionAvailabilityItem quiz;
}

class _ActionAvailabilityItem {
  const _ActionAvailabilityItem({
    required this.available,
    this.ackKey,
    this.acknowledged = false,
  });

  const _ActionAvailabilityItem.available(bool available)
      : this(available: available);

  final bool available;
  final String? ackKey;
  final bool acknowledged;

  bool get showBadge => available && !acknowledged;

  Future<_ActionAvailabilityItem> withAcknowledgement() async {
    final key = ackKey;
    if (key == null || key.isEmpty) return this;
    final prefs = await SharedPreferences.getInstance();
    return _ActionAvailabilityItem(
      available: available,
      ackKey: key,
      acknowledged: prefs.getBool(key) ?? false,
    );
  }

  Future<void> acknowledge() async {
    final key = ackKey;
    if (key == null || key.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }
}

class _ActionBadgeIcon extends StatelessWidget {
  const _ActionBadgeIcon({
    required this.icon,
    required this.showBadge,
  });

  final IconData icon;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        if (showBadge)
          Positioned(
            right: -1,
            top: -1,
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.error,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 1.5,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
