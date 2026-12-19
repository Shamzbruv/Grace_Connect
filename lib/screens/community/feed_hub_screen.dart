import 'package:flutter/material.dart';

import '../../models/reel.dart';
import '../../services/media_playback_coordinator.dart';
import '../../widgets/menu_motion.dart';
import '../reels/reel_grace_screen.dart';
import 'community_feed_screen.dart';
import '../../tutorial/tutorial_screen_scope.dart';

/// Host for the Feed destination's two modes.
///
/// Both panels stay mounted, retaining loaded posts, the current reel,
/// and scroll position throughout the reveal.
class FeedHubScreen extends StatefulWidget {
  const FeedHubScreen({
    super.key,
    this.showFindChurchAction = false,
    this.controller,
    this.isActive = true,
  });

  final bool showFindChurchAction;
  final FeedHubController? controller;
  final bool isActive;

  @override
  State<FeedHubScreen> createState() => _FeedHubScreenState();
}

/// Lets the tab shell toggle modes without reaching into the widget tree.
class FeedHubController extends ValueNotifier<PrimaryFeedMode> {
  FeedHubController() : super(PrimaryFeedMode.community);

  void toggle() => value = value == PrimaryFeedMode.community
      ? PrimaryFeedMode.reelGrace
      : PrimaryFeedMode.community;

  void showReels() => value = PrimaryFeedMode.reelGrace;

  void showCommunity() => value = PrimaryFeedMode.community;
}

class _FeedHubScreenState extends State<FeedHubScreen> {
  late final FeedHubController _controller =
      widget.controller ?? FeedHubController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onModeChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onModeChanged);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _onModeChanged() {
    // Leaving Reel Grace must silence it immediately rather than waiting for
    // a visibility callback that may not arrive while it stays mounted.
    MediaPlaybackCoordinator.instance.stopAll();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final mode = _controller.value;
    return MenuPanelReveal(
      onRevealChanged: (open) =>
          open ? _controller.showReels() : _controller.showCommunity(),
      revealed: mode == PrimaryFeedMode.reelGrace,
      animate: widget.isActive,
      background: TutorialVisibility(
          visible: widget.isActive && mode == PrimaryFeedMode.community,
          child: CommunityFeedScreen(
            showBottomMenu: false,
            showFindChurchAction: widget.showFindChurchAction,
            onShowReels: _controller.showReels,
          )),
      foreground: TutorialVisibility(
          visible: widget.isActive && mode == PrimaryFeedMode.reelGrace,
          child: ReelGraceScreen(
            isActive: widget.isActive && mode == PrimaryFeedMode.reelGrace,
            onShowCommunity: _controller.showCommunity,
          )),
    );
  }
}
