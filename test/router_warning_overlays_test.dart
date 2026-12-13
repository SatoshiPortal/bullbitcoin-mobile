import 'package:apocalypse/apocalypse.dart';
import 'package:backups/backups.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/router.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/overview.dart';

import 'features/overview/support/overview_home_harness.dart';

class _FakeApoc extends Fake implements Apocalypse {
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState(applies: true, on: true),
  );
  @override
  final ValueNotifier<bool> warningDismissed = ValueNotifier(false);
  @override
  void dismissWarning() => warningDismissed.value = true;
}

void main() {
  const apocTitle = 'Quantum apocalypse detected';
  const backupTitle = 'BACKUP YOUR WALLET NOW';

  Future<(_FakeApoc, OverviewHomeHarness, int)> pumpStacked(
    WidgetTester t, {
    bool backupNeeded = true,
  }) async {
    final apoc = _FakeApoc();
    final home = OverviewHomeHarness()..backupAnswer = backupNeeded;
    locator
      ..pushNewScope()
      ..registerSingleton<Apocalypse>(apoc)
      ..registerSingleton<OverviewHomeController>(home.controller);
    addTearDown(() async {
      await locator.popScope();
      apoc.state.dispose();
      apoc.warningDismissed.dispose();
      await t.runAsync(home.close);
    });
    home.source.publish(
      snapshot(OverviewCatalogueStatus.ready, [
        homeWallet('default', isDefault: true, balanceSat: 1000),
      ]),
    );
    await t.runAsync(flushEvents);
    final reads = home.backupReadsStarted;
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          apocalypseLocalizationsDelegate,
          BackupsFeature.localizationsDelegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: const [Locale('en')],
        home: AppRouter.withApocalypseWarning(
          AppRouter.withBackupWarning(const Scaffold(body: Text('Home'))),
        ),
      ),
    );
    await t.pumpAndSettle();
    return (apoc, home, reads);
  }

  testWidgets('apocalypse wins until dismissed or mode off', (t) async {
    final (apoc, home, reads) = await pumpStacked(t);
    expect(find.text(apocTitle), findsOneWidget);
    expect(find.text(backupTitle), findsNothing);
    expect(home.backupReadsStarted, reads);

    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(find.text(apocTitle), findsNothing);
    expect(find.text(backupTitle), findsOneWidget);
    expect(home.backupReadsStarted, reads + 1);

    apoc.warningDismissed.value = false;
    await t.pumpAndSettle();
    expect(find.text(apocTitle), findsOneWidget);
    apoc.state.value = const ApocalypseState(applies: true, on: false);
    await t.pumpAndSettle();
    expect(find.text(apocTitle), findsNothing);
    expect(find.text(backupTitle), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only apocalypse due stays unchanged', (t) async {
    final (_, home, reads) = await pumpStacked(t, backupNeeded: false);
    expect(find.text(apocTitle), findsOneWidget);
    expect(find.text(backupTitle), findsNothing);
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(find.text(apocTitle), findsNothing);
    expect(find.text(backupTitle), findsNothing);
    expect(home.backupReadsStarted, reads);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
