import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

List<BullDockAction> _actions({
  void Function(String label)? onTap,
  String? disabled,
}) {
  return [
    for (final (label, icon) in [
      ('Receive', BullIcons.arrowDownward),
      ('Scan', BullIcons.qrCodeScanner),
      ('Send', BullIcons.arrowUpward),
    ])
      BullDockAction(
        label: label,
        icon: icon,
        onPressed: label == disabled ? null : () => onTap?.call(label),
      ),
  ];
}

void main() {
  testWidgets('hero layout centres the featured slot between two sides', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.fieldManual(AppThemeType.light),
        home: Scaffold(
          body: BullActionDock(actions: _actions(), featuredIndex: 1),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final featured = tester.getSize(find.byTooltip('Scan'));
    expect(featured, const Size(56, 56));
    final left = tester.getSize(find.byTooltip('Receive'));
    final right = tester.getSize(find.byTooltip('Send'));
    expect(left.height, 56);
    expect(right.height, 56);
    expect(left.width, right.width);
    expect(find.text('RECEIVE'), findsOneWidget);
    expect(find.text('SCAN'), findsOneWidget);
  });

  testWidgets('equal layout renders three equal cells', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        BullActionDock(actions: _actions(), style: BullDockStyle.equal),
      ),
    );
    expect(tester.takeException(), isNull);
    final sizes = [
      for (final label in ['Receive', 'Scan', 'Send'])
        tester.getSize(find.byTooltip(label)),
    ];
    expect(sizes[0].height, 56);
    expect(sizes[0].width, sizes[1].width);
    expect(sizes[1].width, sizes[2].width);
  });

  testWidgets('a disabled action keeps its size and stays inert', (
    tester,
  ) async {
    final taps = <String>[];
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(
          BullActionDock(
            actions: _actions(onTap: taps.add, disabled: 'Send'),
            style: BullDockStyle.equal,
          ),
        ),
      );
      final disabled = tester.getSize(find.byTooltip('Send'));
      final enabled = tester.getSize(find.byTooltip('Receive'));
      expect(disabled, enabled);
      await tester.tap(find.byTooltip('Send'));
      expect(taps, isEmpty);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Send')),
        matchesSemantics(
          label: 'Send',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
          hasTapAction: false,
        ),
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('every action exposes its label and fires its callback', (
    tester,
  ) async {
    final taps = <String>[];
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrapWithTheme(BullActionDock(actions: _actions(onTap: taps.add))),
      );
      for (final label in ['Receive', 'Scan', 'Send']) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      for (final label in ['Receive', 'Scan', 'Send']) {
        await tester.tap(find.byTooltip(label));
      }
      expect(taps, ['Receive', 'Scan', 'Send']);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('the dock grows without overflow at 3x text scale', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3)),
          child: Center(
            child: SizedBox(
              width: 390,
              child: BullActionDock(actions: _actions()),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
