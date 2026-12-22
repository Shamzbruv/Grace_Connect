import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/screens/settings/widget_studio.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Widget Studio changes surface without exporting or pinning',
      (tester) async {
    SharedPreferences.setMockInitialValues({'studio.skin': 1});
    await tester.pumpWidget(const MaterialApp(home: WidgetStudioScreen()));
    await tester.tap(find.text('Shortcuts'));
    await tester.pumpAndSettle();
    expect(find.text('Bible'), findsOneWidget);
    expect(find.text('Events'), findsOneWidget);
    expect(find.text('Quiz'), findsOneWidget);
    final grove =
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Grove'));
    expect(grove.selected, isTrue);
    await tester.tap(find.text('Orbit'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Orbit'))
            .selected,
        isTrue);
    await tester.tap(find.text('Lock'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lock Screen widget picker'), findsOneWidget);
    await tester.tap(find.text('Wallpaper'));
    await tester.pump();
    expect(find.text('Shortcuts'), findsNothing);
    expect(find.text('Daily Grace'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
