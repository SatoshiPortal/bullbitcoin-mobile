import 'package:shortcuts/shortcuts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'customization_test.dart' show openEditor;
import 'shortcuts_test.dart' show MemoryStorage;

void main() {
  testWidgets('every available action tile has a long-press drag', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openEditor(
      tester,
      createShortcutsCubit(
        storage: MemoryStorage(),
        warning: (_) {},
        exchangeVisible: Stream.value(true),
        exchangeEntry: Stream.value(true),
      ),
    );
    expect(
      find.byType(LongPressDraggable<Shortcut>, skipOffstage: false),
      findsNWidgets(ShortcutsSurface.wallet.actions.toList().length),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('shortcuts-list')),
        matching: find.byType(IconButton),
      ),
      findsNothing,
    );
  });
}
