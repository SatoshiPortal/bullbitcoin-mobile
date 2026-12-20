import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

void main() {
  testWidgets('shows the security label and a named delete button', (
    tester,
  ) async {
    var deleted = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullServerTile(
          title: 'host:50002',
          statusColor: Colors.green,
          statusLabel: 'Online',
          badgeLabel: 'Encrypted',
          onDelete: () => deleted++,
          deleteTooltip: 'Delete server',
        ),
      ),
    );

    expect(find.bySemanticsLabel('host:50002'), findsOneWidget);
    expect(find.text('Encrypted'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.byTooltip('Delete server'), findsOneWidget);
    expect(
      tester.getSize(find.byTooltip('Delete server')).shortestSide,
      greaterThanOrEqualTo(48),
    );

    await tester.tap(find.byTooltip('Delete server'));
    expect(deleted, 1);
  });

  testWidgets('hides delete and shows the unused label when disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullServerTile(
          title: 'host:50002',
          statusColor: Colors.green,
          statusLabel: 'Online',
          badgeLabel: 'Unencrypted',
          badgeIsWarning: true,
          disabled: true,
          disabledLabel: 'Not used',
        ),
      ),
    );

    expect(find.text('Not used'), findsOneWidget);
    expect(find.text('Online'), findsNothing);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('writes origin, status and security in one caption', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        const BullServerTile(
          title: 'host:50002',
          statusColor: Colors.green,
          statusLabel: 'Online',
          badgeLabel: 'Encrypted',
          originLabel: 'Default',
          showDragHandle: true,
        ),
      ),
    );

    final caption = find.byType(Wrap);
    for (final part in ['Default', 'Online', 'Encrypted']) {
      expect(
        find.descendant(of: caption, matching: find.text(part)),
        findsOneWidget,
      );
    }
    expect(find.byType(BullBadge), findsNothing);
    expect(find.byIcon(BullIcons.dragHandle), findsOneWidget);
  });

  testWidgets('colours the status word when the handle replaces the dot', (
    tester,
  ) async {
    Future<Color?> statusColor({
      required bool handle,
      bool disabled = false,
    }) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullServerTile(
            title: 'host:50002',
            statusColor: Colors.orange,
            statusLabel: 'Offline',
            badgeLabel: 'Encrypted',
            showDragHandle: handle,
            disabled: disabled,
            disabledLabel: 'Not used',
          ),
        ),
      );
      final label = disabled ? 'Not used' : 'Offline';
      return tester.widget<Text>(find.text(label)).style?.color;
    }

    final muted = await statusColor(handle: false);
    expect(muted, isNot(Colors.orange));
    expect(await statusColor(handle: true), Colors.orange);
    expect(await statusColor(handle: true, disabled: true), muted);
  });
}
