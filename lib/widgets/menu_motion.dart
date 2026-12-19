import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../theme/app_motion.dart';

/// Adds a small perspective shift to the horizontal pager while it moves.
class MenuPageMotion extends StatelessWidget {
  const MenuPageMotion({
    super.key,
    required this.controller,
    required this.index,
    required this.arrival,
    required this.arrivalIndex,
    required this.arrivalDirection,
    required this.child,
  });

  final PageController controller;
  final int index;
  final Animation<double> arrival;
  final int? arrivalIndex;
  final double arrivalDirection;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final horizontal =
        Directionality.of(context) == TextDirection.ltr ? 1.0 : -1.0;

    return AnimatedBuilder(
      animation: Listenable.merge([controller, arrival]),
      child: child,
      builder: (context, page) {
        final position =
            controller.hasClients && controller.position.hasViewportDimension
                ? controller.page
                : null;
        final distance =
            reduceMotion ? 0.0 : (index - (position ?? index)).clamp(-1.0, 1.0);
        final arriving =
            !reduceMotion && distance == 0 && index == arrivalIndex;
        final arrivalProgress = Curves.easeOutCubic.transform(arrival.value);
        final turn =
            (arriving ? (1 - arrivalProgress) * arrivalDirection : distance) *
                horizontal;
        final depth = turn.abs();
        final edge = turn >= 0 ? Alignment.centerLeft : Alignment.centerRight;

        final transform = Matrix4.identity()
          ..setEntry(3, 2, depth == 0 ? 0 : 0.001)
          ..setEntry(0, 3, arriving ? turn * 52 : -turn * 18)
          ..rotateY(-turn * 0.045)
          ..multiply(
              Matrix4.diagonal3Values(1 - 0.044 * depth, 1 - 0.044 * depth, 1));

        return Transform(
          alignment: edge,
          transform: transform,
          child: ClipRRect(
              borderRadius: BorderRadius.circular(depth * 24),
              clipBehavior: depth == 0 ? Clip.none : Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  page!,
                  if (depth > 0.001)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: edge,
                            end: -edge,
                            colors: [
                              const Color(0xFF11151D)
                                  .withValues(alpha: depth * 0.13),
                              Colors.transparent,
                            ],
                            stops: const [0, 0.46],
                          ),
                        ),
                      ),
                    ),
                ],
              )),
        );
      },
    );
  }
}

/// Reveals the foreground panel from the trailing edge and keeps both
/// panels mounted so switching preserves their scroll and playback state.
class MenuPanelReveal extends StatefulWidget {
  const MenuPanelReveal({
    super.key,
    this.onRevealChanged,
    required this.revealed,
    required this.animate,
    required this.background,
    required this.foreground,
  });

  final ValueChanged<bool>? onRevealChanged;
  final bool revealed;
  final bool animate;
  final Widget background;
  final Widget foreground;

  @override
  State<MenuPanelReveal> createState() => _MenuPanelRevealState();
}

class _MenuPanelRevealState extends State<MenuPanelReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    value: _target,
    duration: AppMotion.travel,
  );

  bool _handlingRelease = false;
  double get _target => widget.revealed ? 1 : 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _snapToTarget();
  }

  @override
  void didUpdateWidget(MenuPanelReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate || MediaQuery.disableAnimationsOf(context)) {
      _snapToTarget();
    } else if (oldWidget.revealed != widget.revealed && !_handlingRelease) {
      _progress.animateTo(_target, curve: AppMotion.curve);
    }
    _handlingRelease = false;
  }

  // Limit the competing horizontal recognizer to the middle of the toolbar.
  // Keep both system back edges, vertical reels and post galleries untouched.
  void _settle(double velocity, {bool cancel = false}) {
    final open = cancel
        ? widget.revealed
        : velocity.abs() > .85
            ? velocity > 0
            : _progress.value >= .5;
    if (open != widget.revealed) {
      _handlingRelease = true;
      widget.onRevealChanged?.call(open);
    }
    final target = open ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _progress.value = target;
    } else {
      _progress.animateWith(ScrollSpringSimulation(
          AppMotion.settle, _progress.value, target, velocity));
    }
  }

  void _snapToTarget() {
    if (_progress.value != _target || _progress.isAnimating) {
      _progress.value = _target;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final sign = direction == TextDirection.ltr ? -1 : 1;
    final inset = MediaQuery.systemGestureInsetsOf(context);
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, _) {
        final progress = _progress.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: progress == 1,
              child: _activePanel(!widget.revealed, widget.background),
            ),
            Offstage(
              offstage: progress == 0,
              child: ClipRect(
                clipper: _PanelClip(progress, direction),
                child: _activePanel(widget.revealed, widget.foreground),
              ),
            ),
            if (progress > 0 && progress < 1)
              IgnorePointer(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return Stack(
                      children: [
                        PositionedDirectional(
                          start: width * (1 - progress),
                          top: 0,
                          bottom: 0,
                          width: math.min(46, width * progress),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: AlignmentDirectional.centerStart,
                                end: AlignmentDirectional.centerEnd,
                                colors: [
                                  Colors.white.withValues(
                                    alpha: 0.38 * 4 * progress * (1 - progress),
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            if (widget.animate && widget.onRevealChanged != null)
              Positioned(
                left: math.max(28.0, inset.left),
                right: math.max(28.0, inset.right),
                top: MediaQuery.paddingOf(context).top,
                height: kToolbarHeight,
                child: GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (_) => _progress.stop(),
                  onHorizontalDragUpdate: (event) {
                    _progress.value +=
                        sign * event.delta.dx / context.size!.width;
                  },
                  onHorizontalDragCancel: () => _settle(0, cancel: true),
                  onHorizontalDragEnd: (event) => _settle(sign *
                      event.velocity.pixelsPerSecond.dx /
                      context.size!.width),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _activePanel(bool active, Widget child) {
    return IgnorePointer(
      ignoring: !active,
      child: ExcludeSemantics(
        excluding: !active,
        child: ExcludeFocus(
          excluding: !active,
          child: TickerMode(enabled: active, child: child),
        ),
      ),
    );
  }
}

class _PanelClip extends CustomClipper<Rect> {
  const _PanelClip(this.progress, this.direction);

  final double progress;
  final TextDirection direction;

  @override
  Rect getClip(Size size) {
    final width = size.width * progress;
    return Rect.fromLTWH(
      direction == TextDirection.ltr ? size.width - width : 0,
      0,
      width,
      size.height,
    );
  }

  @override
  bool shouldReclip(_PanelClip oldClipper) =>
      oldClipper.progress != progress || oldClipper.direction != direction;
}

/// Keep visited tabs alive while suppressing offscreen animation tickers.
class RetainedTab extends StatefulWidget {
  const RetainedTab({super.key, required this.child, required this.active});
  final Widget child;
  final bool active;
  @override
  State<RetainedTab> createState() => _RetainedTabState();
}

class _RetainedTabState extends State<RetainedTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TickerMode(enabled: widget.active, child: widget.child);
  }
}
