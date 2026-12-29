import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'customization_test.dart' show semanticMove, homeValue;

void main() {
  testWidgets('removing a Home action persists before leaving the editor', (
    tester,
  ) async {
    final storage = _Storage();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ShortcutsFallbackDelegate(),
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: ShortcutsCustomizationView(
          cubit: createShortcutsCubit(
            storage: storage,
            warning: (_) {},
            exchangeVisible: Stream.value(true),
            exchangeEntry: Stream.value(true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = ShortcutsLocalizations.of(
      tester.element(find.byType(ShortcutsCustomizationView)),
    );
    await semanticMove(tester, Shortcut.map, l10n.moveToMore);
    await tester.pumpAndSettle();
    expect(homeValue(storage.value), '["transfer","exchange"]');
    expect(find.byType(ShortcutsCustomizationView), findsOneWidget);
  });
}

class _Storage implements ShortcutsStorage {
  String? value = '{"home":["map","transfer","exchange"],"more":[]}';

  @override
  Future<String?> read(String key) async => value;

  @override
  Future<void> write(String key, String value) async {
    this.value = value;
  }

  @override
  Future<void> remove(String key) async {
    value = null;
  }
}
