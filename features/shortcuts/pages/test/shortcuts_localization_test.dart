import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shortcuts_pages/shortcuts_pages.dart'
    show ShortcutsLocalizations, ShortcutsSettingsPage, WalletShortcutsCard;

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    localizationsDelegates: const [
      ...bullUiLocalizationsDelegates,
      ShortcutsLocalizations.delegate,
    ],
    theme: ThemeData(extensions: testBullExtensions),
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('customization localizes the close action and saving state', (
    tester,
  ) async {
    await _pump(
      tester,
      ShortcutsSettingsPage(
        saving: true,
        editor: const Text('Editor'),
        onClose: () {},
        onReset: () {},
      ),
    );

    expect(find.byTooltip('Close'), findsOneWidget);
    expect(find.text('Saving…'), findsOneWidget);
  });

  testWidgets('the wallet card localizes its More action', (tester) async {
    var opened = false;
    await _pump(
      tester,
      WalletShortcutsCard(
        actions: const [],
        showMore: true,
        loading: false,
        moreBadgeCount: 0,
        onMore: () => opened = true,
        onCustomize: () {},
      ),
    );

    await tester.tap(find.text('More'));
    expect(opened, isTrue);
  });
}
