import 'package:flutter/material.dart';

abstract final class AppMotion {
  static const quick = Duration(milliseconds: 150);
  static const travel = Duration(milliseconds: 295);
  static const curve = Curves.easeOutCubic;
  static const settle = SpringDescription(mass: 1, stiffness: 420, damping: 41);
  static Duration duration(BuildContext context, [Duration normal = quick]) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;
}

/// PageScrollPhysics computes the destination from position and velocity.
/// Keeping its gesture recognizer lets nested horizontal controls win the arena.
class GracePagePhysics extends PageScrollPhysics {
  const GracePagePhysics({super.parent});
  @override
  GracePagePhysics applyTo(ScrollPhysics? ancestor) =>
      GracePagePhysics(parent: buildParent(ancestor));
  @override
  SpringDescription get spring => AppMotion.settle;
}

class PressFeedback extends StatefulWidget {
  const PressFeedback({super.key, required this.child});
  final Widget child;
  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback> {
  bool pressed = false;
  void change(bool next) {
    if (next != pressed) setState(() => pressed = next);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => change(true),
        onPointerUp: (_) => change(false),
        onPointerCancel: (_) => change(false),
        onPointerMove: (event) {
          if (!(Offset.zero & context.size!).contains(event.localPosition)) {
            change(false);
          }
        },
        child: AnimatedScale(
          duration: AppMotion.duration(context),
          curve: AppMotion.curve,
          scale: pressed && !MediaQuery.disableAnimationsOf(context) ? .976 : 1,
          child: widget.child,
        ),
      );
}

/// Keep the platform back recognizers while limiting decorative motion.
class GraceTransitions extends PageTransitionsBuilder {
  const GraceTransitions(this.platform);
  final PageTransitionsBuilder platform;

  @override
  Widget buildTransitions<T>(
      PageRoute<T> route,
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child) {
    if (MediaQuery.disableAnimationsOf(context) &&
        !route.popGestureInProgress) {
      return platform.buildTransitions(
          route,
          context,
          const AlwaysStoppedAnimation(1),
          const AlwaysStoppedAnimation(0),
          child);
    }
    return platform.buildTransitions(
        route, context, animation, secondaryAnimation, child);
  }
}
