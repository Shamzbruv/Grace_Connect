import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/widgets/menu_motion.dart';

void main() {
  testWidgets('reveal keeps both panels mounted and only accepts active taps',
      (tester) async {
    final mode = ValueNotifier(false);
    addTearDown(mode.dispose);
    final background = GlobalKey<_CounterPanelState>();
    final foreground = GlobalKey<_CounterPanelState>();
    await tester.pumpWidget(_panelApp(mode, background, foreground));

    await tester.tapAt(const Offset(200, 300));
    await tester.pump();
    expect(background.currentState!.taps, 1);

    mode.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final clip = _revealBounds(tester);
    expect(clip.left, greaterThan(0));
    expect(clip.width, greaterThan(0));
    await tester.tapAt(Offset(clip.left / 2, 300));
    await tester.tapAt(Offset(clip.center.dx, 300));
    expect(background.currentState!.taps, 1);
    expect(foreground.currentState!.taps, 1);

    mode.value = false;
    await tester.pump();
    expect(_revealBounds(tester).left, closeTo(clip.left, 1));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 300));
    expect(background.currentState!.taps, 2);
    expect(foreground.currentState!.taps, 1);
  });

  testWidgets('reduced motion switches panels immediately', (tester) async {
    final mode = ValueNotifier(false);
    addTearDown(mode.dispose);
    await tester.pumpWidget(
        _panelApp(mode, GlobalKey(), GlobalKey(), reduceMotion: true));

    mode.value = true;
    await tester.pump();

    expect(_revealBounds(tester).left, 0);
    mode.value = false;
    await tester.pump();
    expect(
        find.byWidgetPredicate(
            (widget) => widget is ClipRect && widget.clipper != null),
        findsNothing);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets('menu motion follows swipes, reduceMotion=$reduceMotion',
        (tester) async {
      final controller = PageController();
      addTearDown(controller.dispose);
      const pageKey = ValueKey('menu-page');
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: PageView(
            controller: controller,
            children: [
              MenuPageMotion(
                key: pageKey,
                controller: controller,
                index: 0,
                arrival: const AlwaysStoppedAnimation(1.0),
                arrivalIndex: null,
                arrivalDirection: 0,
                child: const ColoredBox(color: Colors.white),
              ),
              const ColoredBox(color: Colors.black),
            ],
          ),
        ),
      ));

      final transform = find.descendant(
        of: find.byKey(pageKey),
        matching: find.byType(Transform),
      );
      expect(
          tester.widget<Transform>(transform).transform.isIdentity(), isTrue);
      final gesture = await tester.startGesture(const Offset(500, 300));
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      expect(
        tester.widget<Transform>(transform).transform.isIdentity(),
        reduceMotion,
      );
      await gesture.up();
      await tester.pumpAndSettle();
    });
  }
}

Widget _panelApp(
  ValueNotifier<bool> mode,
  GlobalKey<_CounterPanelState> background,
  GlobalKey<_CounterPanelState> foreground, {
  bool reduceMotion = false,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: ValueListenableBuilder<bool>(
        valueListenable: mode,
        builder: (context, revealed, _) => MenuPanelReveal(
          revealed: revealed,
          animate: true,
          background: _CounterPanel(key: background),
          foreground: _CounterPanel(key: foreground),
        ),
      ),
    ),
  );
}

Rect _revealBounds(WidgetTester tester) {
  final clip = find.byWidgetPredicate(
    (widget) => widget is ClipRect && widget.clipper != null,
  );
  return tester.widget<ClipRect>(clip).clipper!.getClip(tester.getSize(clip));
}

class _CounterPanel extends StatefulWidget {
  const _CounterPanel({super.key});

  @override
  State<_CounterPanel> createState() => _CounterPanelState();
}

class _CounterPanelState extends State<_CounterPanel> {
  int taps = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => taps++),
      child: const SizedBox.expand(),
    );
  }
}
