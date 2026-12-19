import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/widgets/menu_motion.dart';
import 'package:grace_connect/theme/app_motion.dart';

void main() {
  testWidgets(
      'Finger reversal cancels tab change, fling commits and a distant tab retains scroll',
      (tester) async {
    final pager = PageController();
    final list = ScrollController(keepScrollOffset: false);
    addTearDown(pager.dispose);
    addTearDown(list.dispose);
    await tester.pumpWidget(MaterialApp(
        home: PageView(
            controller: pager,
            pageSnapping: false,
            physics: const GracePagePhysics(parent: ClampingScrollPhysics()),
            children: [
          RetainedTab(
              active: true,
              child: ListView.builder(
                  controller: list,
                  itemExtent: 50,
                  itemCount: 100,
                  itemBuilder: (_, i) => Text('item $i'))),
          const Text('middle'),
          const Text('end')
        ])));
    list.jumpTo(250);
    final drag = await tester.startGesture(const Offset(730, 260));
    // Cross touch slop first. Motion after acceptance drives the scroll offset.
    await drag.moveBy(const Offset(-30, 0));
    await tester.pump();
    await drag.moveBy(const Offset(-490, 0));
    await tester.pump();
    expect(pager.page, greaterThan(.5));
    await drag.moveBy(const Offset(450, 0));
    await tester.pump(const Duration(milliseconds: 200));
    await drag.up();
    await tester.pumpAndSettle();
    expect(pager.page, 0);
    await tester.fling(find.byType(PageView), const Offset(-170, 0), 1200);
    await tester.pumpAndSettle();
    expect(pager.page, 1);
    pager.jumpToPage(2);
    await tester.pumpAndSettle();
    expect(list.hasClients, isTrue);
    pager.jumpToPage(0);
    await tester.pumpAndSettle();
    expect(list.offset, 250);
  });
  testWidgets(
      'Toolbar swipe follows and reverses while horizontal content owns its own gestures',
      (tester) async {
    final mode = ValueNotifier(false);
    final gallery = PageController();
    addTearDown(mode.dispose);
    addTearDown(gallery.dispose);
    await tester.pumpWidget(MaterialApp(
        home: ValueListenableBuilder<bool>(
            valueListenable: mode,
            builder: (_, open, child) => MenuPanelReveal(
                revealed: open,
                animate: true,
                onRevealChanged: (v) => mode.value = v,
                background: Column(children: [
                  const SizedBox(height: 60),
                  Expanded(
                      child: PageView(
                          controller: gallery,
                          children: const [Text('one'), Text('two')]))
                ]),
                foreground: const ColoredBox(color: Colors.black)))));
    await tester.fling(find.byType(PageView), const Offset(-480, 0), 900);
    await tester.pumpAndSettle();
    expect(gallery.page, 1);
    expect(mode.value, isFalse);
    final drag = await tester.startGesture(const Offset(730, 32));
    // Cross touch slop first. Motion after acceptance drives the scroll offset.
    await drag.moveBy(const Offset(-30, 0));
    await tester.pump();
    await drag.moveBy(const Offset(-490, 0));
    await tester.pump();
    final clip =
        find.byWidgetPredicate((w) => w is ClipRect && w.clipper != null);
    final revealed =
        tester.widget<ClipRect>(clip).clipper!.getClip(tester.getSize(clip));
    expect(revealed.width, greaterThan(400));
    expect(revealed.width, lessThan(600));
    await drag.moveBy(const Offset(440, 0));
    await tester.pump(const Duration(milliseconds: 180));
    await drag.up();
    await tester.pumpAndSettle();
    expect(mode.value, isFalse);
    await tester.flingFrom(const Offset(710, 32), const Offset(-270, 0), 1000);
    await tester.pumpAndSettle();
    expect(mode.value, isTrue);
  });
}
