import 'package:bull_ui/bull_ui.dart'
    show
        BullShortcut,
        BullShortcutBar,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:coins_pages/coins_pages.dart' show CoinsLocalizations;
import 'package:coins_pages/src/coins_selection_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget buildApp(
    CoinsSelectionActionsData data, {
    Brightness brightness = Brightness.light,
    VoidCallback? onLabel,
    VoidCallback? onSend,
    VoidCallback? onSweep,
    VoidCallback? onFreeze,
    VoidCallback? onUnfreeze,
  }) => MaterialApp(
    theme: testBullThemeData(brightness),
    localizationsDelegates: [
      CoinsLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    supportedLocales: BullUiLocalizations.supportedLocales,
    home: Scaffold(
      bottomNavigationBar: CoinsSelectionBar(
        data: data,
        onLabel: onLabel ?? () {},
        onSend: onSend ?? () {},
        onSweep: onSweep ?? () {},
        onFreeze: onFreeze ?? () {},
        onUnfreeze: onUnfreeze ?? () {},
      ),
    ),
  );

  testWidgets(
    'renders a horizontal BullShortcutBar of four actions in order and fires each callback once',
    (tester) async {
      var labelTaps = 0;
      var sends = 0;
      var sweeps = 0;
      var freezes = 0;
      var unfreezes = 0;

      await tester.pumpWidget(
        buildApp(
          (canLabel: true, canSpend: true, canFreeze: true, canUnfreeze: false),
          onLabel: () => labelTaps++,
          onSend: () => sends++,
          onSweep: () => sweeps++,
          onFreeze: () => freezes++,
          onUnfreeze: () => unfreezes++,
        ),
      );

      expect(find.byType(BullShortcutBar), findsOneWidget);
      expect(find.byType(BullShortcut), findsNWidgets(4));

      final labelPos = tester.getTopLeft(find.text('Label'));
      final freezePos = tester.getTopLeft(find.text('Freeze'));
      final sweepPos = tester.getTopLeft(find.text('Sweep'));
      final sendPos = tester.getTopLeft(find.text('Send'));
      expect(labelPos.dx, lessThan(freezePos.dx));
      expect(freezePos.dx, lessThan(sweepPos.dx));
      expect(sweepPos.dx, lessThan(sendPos.dx));
      expect(labelPos.dy, freezePos.dy);
      expect(freezePos.dy, sweepPos.dy);
      expect(sweepPos.dy, sendPos.dy);

      await tester.tap(find.text('Label'));
      await tester.tap(find.text('Freeze'));
      await tester.tap(find.text('Sweep'));
      await tester.tap(find.text('Send'));
      expect((labelTaps, freezes, sweeps, sends), (1, 1, 1, 1));

      await tester.pumpWidget(
        buildApp((
          canLabel: true,
          canSpend: false,
          canFreeze: false,
          canUnfreeze: true,
        ), onUnfreeze: () => unfreezes++),
      );
      expect(find.text('Freeze'), findsNothing);
      await tester.tap(find.text('Unfreeze'));
      expect(unfreezes, 1);
    },
  );

  final cases =
      <
        ({
          String name,
          CoinsSelectionActionsData data,
          List<({String label, bool enabled})> expected,
        })
      >[
        (
          name: 'none selected',
          data: (
            canLabel: false,
            canSpend: false,
            canFreeze: false,
            canUnfreeze: false,
          ),
          expected: [
            (label: 'Label', enabled: false),
            (label: 'Freeze', enabled: false),
            (label: 'Sweep', enabled: false),
            (label: 'Send', enabled: false),
          ],
        ),
        (
          name: 'one spendable selected',
          data: (
            canLabel: true,
            canSpend: true,
            canFreeze: true,
            canUnfreeze: false,
          ),
          expected: [
            (label: 'Label', enabled: true),
            (label: 'Freeze', enabled: true),
            (label: 'Sweep', enabled: true),
            (label: 'Send', enabled: true),
          ],
        ),
        (
          name: 'only frozen selected',
          data: (
            canLabel: true,
            canSpend: false,
            canFreeze: false,
            canUnfreeze: true,
          ),
          expected: [
            (label: 'Label', enabled: true),
            (label: 'Unfreeze', enabled: true),
            (label: 'Sweep', enabled: false),
            (label: 'Send', enabled: false),
          ],
        ),
        (
          name: 'mixed frozen and spendable selected',
          data: (
            canLabel: true,
            canSpend: false,
            canFreeze: false,
            canUnfreeze: false,
          ),
          expected: [
            (label: 'Label', enabled: true),
            (label: 'Freeze', enabled: false),
            (label: 'Sweep', enabled: false),
            (label: 'Send', enabled: false),
          ],
        ),
      ];

  for (final c in cases) {
    testWidgets('disabled states and semantics (${c.name})', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(buildApp(c.data));

      for (final item in c.expected) {
        final finder = find.widgetWithText(BullShortcut, item.label);
        expect(finder, findsOneWidget);
        expect(tester.widget<BullShortcut>(finder).disabled, !item.enabled);
        expect(
          tester.getSemantics(finder),
          matchesSemantics(
            label: item.label,
            isButton: true,
            hasEnabledState: true,
            isEnabled: item.enabled,
            hasTapAction: item.enabled,
          ),
        );
      }

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });
  }

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets('fits at 320 dp with 1.3x text scale ($brightness)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: buildApp((
            canLabel: true,
            canSpend: true,
            canFreeze: true,
            canUnfreeze: false,
          ), brightness: brightness),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (var i = 0; i < 4; i++) {
        final size = tester.getSize(find.byType(BullShortcut).at(i));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    });
  }
}
