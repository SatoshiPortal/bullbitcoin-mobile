import 'dart:ui' show Tristate;

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_app.dart';

Widget _card({bool? selected, VoidCallback? onTap}) => wrapWithTheme(
  BullBackupOptionCard(
    icon: const Icon(Icons.folder),
    title: 'Custom location',
    description: 'A folder you choose',
    selected: selected,
    onTap: onTap ?? () {},
  ),
);

void main() {
  group('BullBackupOptionCard', () {
    testWidgets('a navigation card shows the arrow and no selection', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_card());

      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      final data = tester.getSemantics(find.bySemanticsLabel(RegExp('Custom')));
      expect(data.flagsCollection.isSelected, Tristate.none);
      expect(data.flagsCollection.isInMutuallyExclusiveGroup, isFalse);
      handle.dispose();
    });

    testWidgets('a choice exposes selected and unselected states', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_card(selected: false));

      expect(find.byIcon(Icons.arrow_forward), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      var data = tester.getSemantics(find.bySemanticsLabel(RegExp('Custom')));
      expect(data.flagsCollection.isSelected, Tristate.isFalse);
      expect(data.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
      expect(data.flagsCollection.isButton, isTrue);

      await tester.pumpWidget(_card(selected: true));
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      data = tester.getSemantics(find.bySemanticsLabel(RegExp('Custom')));
      expect(data.flagsCollection.isSelected, Tristate.isTrue);
      handle.dispose();
    });

    testWidgets('tapping a choice calls onTap', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_card(selected: false, onTap: () => taps++));

      await tester.tap(find.text('Custom location'));
      expect(taps, 1);
    });

    testWidgets('a choice meets the tap target guidelines', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_card(selected: true));

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });
}
