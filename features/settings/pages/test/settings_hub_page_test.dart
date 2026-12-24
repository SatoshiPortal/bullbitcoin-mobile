import 'package:bull_ui/bull_ui.dart'
    show BullListGroup, BullListRow, SettingsInlineLabel;
import 'package:settings_pages/settings_pages.dart'
    show SettingsHubEntry, SettingsHubPage;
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
    void Function()? onSevenTapVersion,
    ValueChanged<int>? onRemainingTapsVersion,
    String? appVersion = '1.2.3',
  }) => SettingsHubPage(
    title: 'Settings',
    searchHint: 'Search settings',
    onSearch: onSearch ?? () {},
    entries: entries,
    appVersion: appVersion,
    appVersionLabel: 'Version ',
    onCopyVersion: onCopyVersion,
    onSevenTapVersion: onSevenTapVersion,
    onRemainingTapsVersion: onRemainingTapsVersion,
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

  testWidgets('root rows share one list, including the final warning', (
    tester,
  ) async {
    const titles = [
      'App',
      'Backup',
      'Wallet',
      'Exchange',
      'Status',
      'About',
      'Danger Zone',
    ];
    for (final unlocked in [false, true]) {
      final visible = unlocked ? titles : titles.take(titles.length - 1);
      await tester.pumpWidget(
        app(
          hub(
            entries: [
              for (final title in visible)
                SettingsHubEntry(
                  title: title,
                  icon: Icons.warning_amber_rounded,
                  isSuperuser: title == 'Danger Zone',
                  status: switch (title) {
                    'Exchange' => const SettingsInlineLabel('On'),
                    'Status' => const SettingsInlineLabel('Degraded'),
                    _ => null,
                  },
                  onTap: _noop,
                ),
            ],
          ),
        ),
      );
      final list = find.byType(BullListGroup);
      expect(list, findsOneWidget);
      final rows = tester.widgetList<BullListRow>(
        find.descendant(of: list, matching: find.byType(BullListRow)),
      );
      expect(rows.map((row) => row.title), orderedEquals(visible));
      expect(
        find.descendant(of: list, matching: find.byType(Divider)),
        findsNWidgets(visible.length - 1),
      );
      expect(find.text('SUPERUSER'), findsNothing);
      expect(
        tester.getTopRight(find.text('On')).dx,
        tester.getTopRight(find.text('Degraded')).dx,
      );
      expect(
        tester.getTopLeft(find.text('On')).dx,
        greaterThan(tester.getTopRight(find.text('Exchange')).dx),
      );
      if (unlocked) {
        expect(rows.last.titleColor, testBullTheme.error);
        expect(rows.last.iconColor, testBullTheme.error);
      }
    }
  });

  testWidgets('the search entry point and the version line report theirs', (
    tester,
  ) async {
    var searches = 0;
    var copies = 0;
    var sevenTaps = 0;
    final countdown = <int>[];
    await tester.pumpWidget(
      app(
        hub(
          onSearch: () => searches++,
          onCopyVersion: () => copies++,
          onSevenTapVersion: () => sevenTaps++,
          onRemainingTapsVersion: countdown.add,
        ),
      ),
    );

    await tester.tap(find.byTooltip('Search settings'));
    expect(searches, 1);

    expect(find.text('1.2.3'), findsOneWidget);
    expect(find.textContaining('Version '), findsNothing);
    expect(find.byIcon(Icons.copy_outlined), findsNothing);
    await tester.tap(find.text('1.2.3'));
    expect(copies, 0);
    expect(sevenTaps, 0);
    expect(countdown, isEmpty);

    for (var i = 0; i < 6; i++) {
      await tester.tap(find.text('1.2.3'));
    }
    expect(copies, 0);
    expect(sevenTaps, 1);
    expect(countdown, [3, 2, 1]);

    await tester.longPress(find.text('1.2.3'));
    expect(copies, 1);
  });

  testWidgets('no version footer without a version', (tester) async {
    await tester.pumpWidget(app(hub(appVersion: null)));
    expect(find.text('1.2.3'), findsNothing);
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
          onCopyVersion: _noop,
          onSevenTapVersion: _noop,
          entries: [
            SettingsHubEntry(
              title: 'PIN settings',
              icon: Icons.pin,
              onTap: () {},
            ),
            const SettingsHubEntry(
              title: 'Services',
              icon: Icons.monitor_heart,
              status: Text('Degraded'),
              onTap: _noop,
            ),
          ],
        ),
      ),
    );

    expect(
      tester.getSemantics(find.bySemanticsLabel('Settings')),
      isSemantics(label: 'Settings', isHeader: true),
    );
    final search = tester.getSemantics(find.byTooltip('Search settings'));
    expect(
      search,
      isSemantics(
        tooltip: 'Search settings',
        isButton: true,
        hasTapAction: true,
      ),
    );
    final row = tester.getSemantics(find.bySemanticsLabel('PIN settings'));
    expect(
      row,
      isSemantics(label: 'PIN settings', isButton: true, hasTapAction: true),
    );
    final version = tester.getSemantics(find.bySemanticsLabel('1.2.3'));
    expect(
      version,
      isSemantics(
        label: '1.2.3',
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    handle.dispose();
  });
}

void _noop() {}
