import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    home: page,
  );

  SettingsHubPage hub({
    List<SettingsHubEntry> entries = const [],
    void Function()? onSearch,
    void Function()? onCopyVersion,
    String? appVersion = '1.2.3',
  }) => SettingsHubPage(
    title: 'Settings',
    searchHint: 'Search settings',
    onSearch: onSearch ?? () {},
    entries: entries,
    appVersion: appVersion,
    appVersionLabel: 'Version ',
    onCopyVersion: onCopyVersion,
  );

  testWidgets('a row reports the tap the feature gave it', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(
      app(
        hub(
          entries: [
            SettingsHubEntry(
              title: 'PIN settings',
              icon: Icons.pin,
              onTap: () => taps.add('pin'),
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('PIN settings'));
    expect(taps, ['pin']);
  });

  testWidgets('the search entry point and the version line report theirs', (
    tester,
  ) async {
    var searches = 0;
    var copies = 0;
    await tester.pumpWidget(
      app(hub(onSearch: () => searches++, onCopyVersion: () => copies++)),
    );

    await tester.tap(find.byKey(const Key('settings-search-bar')));
    expect(searches, 1);

    expect(find.text('Version 1.2.3'), findsOneWidget);
    await tester.tap(find.text('Version 1.2.3'));
    expect(copies, 1);
  });

  testWidgets('no version footer without a version', (tester) async {
    await tester.pumpWidget(app(hub(appVersion: null)));
    expect(find.textContaining('Version '), findsNothing);
  });

  // AGENTS.md "Accessibility": every control is drivable by name, and a screen
  // title is a header.
  testWidgets('every control and its state are in the semantics tree', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      app(
        hub(
          entries: [
            SettingsHubEntry(
              title: 'PIN settings',
              icon: Icons.pin,
              onTap: () {},
            ),
            const SettingsHubEntry(
              title: 'Services',
              icon: Icons.monitor_heart,
              leading: SettingsHealthIcon(
                icon: Icons.monitor_heart,
                health: SettingsEntryHealth.unhealthy,
              ),
              onTap: _noop,
            ),
          ],
        ),
      ),
    );

    expect(
      tester.getSemantics(find.text('Settings')),
      isSemantics(label: 'Settings', isHeader: true),
    );
    final search = tester.getSemantics(
      find.bySemanticsLabel('Search settings'),
    );
    expect(search.getSemanticsData().label, 'Search settings');
    expect(search.getSemanticsData().tooltip, isEmpty);
    expect(
      search,
      isSemantics(label: 'Search settings', isButton: true, hasTapAction: true),
    );
    final row = tester.getSemantics(find.bySemanticsLabel('PIN settings'));
    expect(
      row,
      isSemantics(label: 'PIN settings', isButton: true, hasTapAction: true),
    );

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    handle.dispose();
  });
}

void _noop() {}
