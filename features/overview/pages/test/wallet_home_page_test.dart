import 'package:overview_pages/overview_pages.dart'
    show
        HomeElectrumWarning,
        HomeWarningCarousel,
        HomeWarningDestination,
        OverviewLocalizations,
        WalletCard,
        WalletCardList,
        WalletHomePage,
        WalletPaymentActions,
        WalletHomeTopSection;

import 'dart:async';
import 'dart:ui' show SemanticsAction, SemanticsFlags, Tristate;

import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

void main() {
  testWidgets('home pull keeps wallet sync progress but has no global line', (
    tester,
  ) async {
    final syncing = ValueNotifier(false);
    addTearDown(syncing.dispose);
    final work = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: const [
          OverviewLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: syncing,
              builder: (context, isSyncing, _) => WalletHomePage(
                waitForRefresh: () async {},
                onRefresh: () {
                  syncing.value = true;
                  return work.future;
                },
                headerBackgroundHeight: (_) => 80,
                header: const SizedBox(height: 80),
                wallets: WalletCardList(
                  unavailableLabel: 'Balance unavailable',
                  rows: [
                    (
                      title: 'Bitcoin wallet',
                      description: null,
                      balanceSat: 21000,
                      isSyncing: isSyncing,
                    ),
                  ],
                ),
                bottomActions: const SizedBox(height: 52),
              ),
            ),
          ),
        ),
      ),
    );

    final card = find.byType(WalletCard);
    final top = tester.getTopLeft(card).dy;
    final pull = await tester.startGesture(const Offset(200, 140));
    await pull.moveBy(const Offset(0, 60));
    await tester.pump(const Duration(milliseconds: 40));
    await pull.moveBy(const Offset(0, 230));
    await tester.pump(const Duration(milliseconds: 40));
    expect(tester.getTopLeft(card).dy, greaterThan(top + 80));
    await pull.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 350));
    expect(syncing.value, isTrue);
    expect(find.byKey(const ValueKey('bull-refresh-cubes')), findsOneWidget);
    expect(find.byKey(const ValueKey('bull-refresh-progress')), findsNothing);
    final progress = find.descendant(
      of: card,
      matching: find.byType(LinearProgressIndicator),
    );
    expect(progress, findsOneWidget);
    expect(
      tester
          .element(progress)
          .findAncestorWidgetOfExactType<FadeTransition>()
          ?.opacity
          .value,
      greaterThan(0),
    );
    syncing.value = false;
    work.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('home joins foreground refresh and moves only the pull planes', (
    tester,
  ) async {
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    final foreground = Completer<void>();
    var waits = 0;
    var pulls = 0;
    const headerKey = ValueKey('total band');
    const walletsKey = ValueKey('wallet rows');
    const actionsKey = ValueKey('payment actions');
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: active,
            builder: (_, refreshing, _) => WalletHomePage(
              isRefreshing: refreshing,
              waitForRefresh: () {
                waits++;
                return foreground.future;
              },
              onRefresh: () async => pulls++,
              headerBackgroundHeight: (_) => 80,
              header: const SizedBox(key: headerKey, height: 80),
              wallets: SizedBox(
                key: walletsKey,
                height: 650,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: BullFadingLinearProgress(trigger: refreshing),
                ),
              ),
              bottomActions: const SizedBox(key: actionsKey, height: 52),
            ),
          ),
        ),
      ),
    );
    final header = find.byKey(headerKey);
    final wallets = find.byKey(walletsKey);
    final actions = find.byKey(actionsKey);
    final headerAtRest = tester.getRect(header);
    final walletsAtRest = tester.getRect(wallets);
    final actionsAtRest = tester.getRect(actions);

    active.value = true;
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 96));
    expect(waits, 1);
    expect(pulls, 0);
    expect(tester.getRect(header), headerAtRest);
    expect(tester.getRect(wallets), walletsAtRest);
    expect(tester.getRect(actions), actionsAtRest);
    expect(find.byKey(const ValueKey('bull-refresh-cubes')), findsNothing);
    expect(find.byKey(const ValueKey('bull-refresh-progress')), findsNothing);
    expect(
      find.descendant(
        of: wallets,
        matching: find.byType(LinearProgressIndicator),
      ),
      findsOneWidget,
    );
    active.value = false;
    foreground.complete();
    await tester.pumpAndSettle();
    expect(tester.getRect(header), headerAtRest);
    expect(tester.getRect(wallets), walletsAtRest);

    final drag = await tester.startGesture(const Offset(200, 160));
    await drag.moveBy(const Offset(0, 60));
    await drag.moveBy(const Offset(0, 250));
    await tester.pump();
    final displacement = tester.getTopLeft(wallets).dy - walletsAtRest.top;
    expect(displacement, greaterThan(80));
    expect(
      tester.getTopLeft(header).dy - headerAtRest.top,
      closeTo(displacement * .25, .1),
    );
    expect(tester.getRect(actions), actionsAtRest);
    expect(pulls, 0);
    await drag.up();
    await tester.pumpAndSettle();
    expect(waits, 1);
    expect(pulls, 1);
    expect(tester.getRect(header), headerAtRest);
    expect(tester.getRect(wallets), walletsAtRest);
    expect(tester.getRect(actions), actionsAtRest);
  });

  testWidgets('home payment actions stay on screen over long content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: const [
          OverviewLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: Scaffold(
          body: WalletHomePage(
            waitForRefresh: () async {},
            onRefresh: () async {},
            headerBackgroundHeight: (_) => 80,
            header: const SizedBox(height: 80),
            wallets: Column(
              children: [
                for (var i = 0; i < 20; i++)
                  SizedBox(
                    key: i == 19 ? const ValueKey('last-wallet') : null,
                    height: 80,
                    child: Text('Wallet $i'),
                  ),
              ],
            ),
            // The real bar, so the reserved space is checked against its true height.
            bottomActions: WalletPaymentActions(
              key: const ValueKey('actions'),
              onReceive: () {},
              onSend: () {},
            ),
          ),
        ),
      ),
    );
    final actions = find.byKey(const ValueKey('actions'));
    final resting = tester.getRect(actions);
    expect(resting.bottom, lessThanOrEqualTo(844));

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.getRect(actions), resting);
    // The last wallet ends at the bar: its bottom edge reaches no lower than the 16 dp of padding above the buttons.
    expect(
      tester.getRect(find.byKey(const ValueKey('last-wallet'))).bottom,
      lessThanOrEqualTo(resting.top - 16),
    );
  });

  testWidgets('home exposes wallet, privacy and named payment actions', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final selections = <int>[];
    var sent = 0;
    var received = 0;
    var refreshes = 0;
    var silentOpens = 0;
    final warningsOpened = <HomeWarningDestination>[];
    var hidden = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        localizationsDelegates: const [
          OverviewLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: StatefulBuilder(
          builder: (context, setState) => BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: BitcoinUnit.sats,
              hideAmounts: hidden,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: Scaffold(
              body: WalletHomePage(
                waitForRefresh: () async {},
                onRefresh: () async {
                  refreshes++;
                },
                headerBackgroundHeight: (_) => 80,
                header: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Semantics(
                    key: const ValueKey('test-privacy-toggle'),
                    toggled: !hidden,
                    child: IconButton(
                      tooltip: hidden ? 'Show amounts' : 'Hide amounts',
                      onPressed: () => setState(() => hidden = !hidden),
                      icon: Icon(
                        hidden ? Icons.visibility_off : Icons.visibility,
                      ),
                    ),
                  ),
                ),
                warnings: HomeWarningCarousel(
                  network: [
                    HomeWarningCarousel.electrumWarning(
                      context,
                      HomeElectrumWarning.bitcoin,
                    ),
                  ],
                  swap: null,
                  load: null,
                  backup: null,
                  onOpen: warningsOpened.add,
                ),
                wallets: WalletCardList(
                  unavailableLabel: 'Balance unavailable',
                  rows: const [
                    (
                      title: 'Bitcoin wallet',
                      description: null,
                      balanceSat: 21000,
                      isSyncing: false,
                    ),
                  ],
                  onSelectWallet: selections.add,
                  silent: (
                    title: 'Silent Payments',
                    description: 'Private payments',
                    balanceSat: 5000,
                    isSyncing: false,
                  ),
                  onOpenSilent: () => silentOpens++,
                ),
                bottomActions: BullReceiveSendButtons(
                  receiveLabel: 'Receive',
                  sendLabel: 'Send',
                  onReceive: () => received++,
                  onSend: () => sent++,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final send = find.bySemanticsLabel(RegExp(r'^Send$'));
    expect(send, findsOneWidget);
    expect(
      tester.getSemantics(send),
      matchesSemantics(
        label: 'Send',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
        textDirection: TextDirection.ltr,
      ),
    );
    final wallet = find.bySemanticsLabel(
      RegExp(r'Bitcoin wallet[\s\S]*21,000 sats'),
    );
    final silent = find.bySemanticsLabel(RegExp(r'^Silent Payments'));
    final copy = OverviewLocalizations.of(
      tester.element(find.byType(HomeWarningCarousel)),
    );
    final warning = find.bySemanticsLabel(
      '${copy.walletWarningElectrumBitcoinDown}\n${copy.walletWarningElectrumAction}',
    );
    expect(wallet, findsOneWidget);
    expect(silent, findsOneWidget);
    expect(warning, findsOneWidget);
    expect(
      tester.getSemantics(wallet).getSemanticsData().flagsCollection.isButton,
      isTrue,
    );
    expect(find.byTooltip('Hide amounts'), findsOneWidget);
    SemanticsFlags eyeFlags() => tester
        .getSemantics(find.byKey(const ValueKey('test-privacy-toggle')))
        .getSemanticsData()
        .flagsCollection;
    expect(eyeFlags().isToggled, Tristate.isTrue);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await tester.tap(send);
    await tester.tap(find.bySemanticsLabel('Receive'));
    await tester.tap(wallet);
    await tester.tap(silent);
    await tester.tap(warning);
    expect(sent, 1);
    expect(received, 1);
    expect(selections, [0]);
    expect(silentOpens, 1);
    expect(warningsOpened, [HomeWarningDestination.electrum]);

    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pump();
    expect(find.byTooltip('Show amounts'), findsOneWidget);
    expect(eyeFlags().isToggled, Tristate.isFalse);
    expect(wallet, findsNothing);

    final refresh = tester.getSemantics(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.customSemanticsActions != null,
      ),
    );
    final action = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Refresh'),
    );
    expect(
      refresh.getSemanticsData().customSemanticsActionIds,
      contains(action),
    );
    refresh.owner?.performAction(
      refresh.id,
      SemanticsAction.customAction,
      action,
    );
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    semantics.dispose();
  });

  testWidgets('tapping Home total balance switches wallet row units in sync', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.dark),
        localizationsDelegates: const [
          OverviewLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: BitcoinUnit.sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: Scaffold(
            body: WalletHomePage(
              waitForRefresh: () async {},
              onRefresh: () async {},
              headerBackgroundHeight: WalletHomeTopSection.minBackgroundHeight,
              header: const WalletHomeTopSection(
                actions: SizedBox(height: 48),
                totalSat: 1250000,
                isLoading: false,
                hideAmounts: false,
              ),
              wallets: const WalletCardList(
                unavailableLabel: 'Unavailable',
                rows: [
                  (
                    title: 'Bitcoin',
                    description: null,
                    balanceSat: 1000000,
                    isSyncing: false,
                  ),
                  (
                    title: 'Instant',
                    description: null,
                    balanceSat: 250000,
                    isSyncing: false,
                  ),
                ],
              ),
              bottomActions: const SizedBox(height: 52),
            ),
          ),
        ),
      ),
    );

    expect(find.text('1,250,000'), findsOneWidget);
    expect(find.text('SATS'), findsOneWidget);
    expect(find.text('1,000,000'), findsOneWidget);
    expect(find.text('250,000'), findsOneWidget);

    await tester.tap(find.text('1,250,000'));
    await tester.pump();

    expect(find.text('0.0125'), findsOneWidget);
    expect(find.text('BTC'), findsOneWidget);
    expect(find.text('0.01'), findsOneWidget);
    expect(find.text('0.0025'), findsOneWidget);
  });

  testWidgets(
    'wallet card aligns title and network line at content edge without marker',
    (tester) async {
      final semantics = tester.ensureSemantics();
      for (final (title, desc, balance, syncing) in const [
        ('Secure Bitcoin', 'Bitcoin network', 340000, false),
        ('Instant payments', 'Liquid and Lightning', 275000, false),
        ('Cold storage', 'Watch-Only', 0, false),
        ('Syncing wallet', 'Bitcoin network', null, true),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: testBullThemeData(Brightness.dark),
            localizationsDelegates: const [
              OverviewLocalizations.delegate,
              ...bullUiLocalizationsDelegates,
            ],
            home: Scaffold(
              body: WalletCard(
                title: title,
                description: desc,
                balanceSat: balance,
                isSyncing: syncing,
                onTap: () {},
              ),
            ),
          ),
        );
        final cardRect = tester.getRect(find.byType(WalletCard));
        final titleRect = tester.getRect(find.text(title));
        // 1 dp card border + 14 dp content padding.
        expect(titleRect.left, closeTo(cardRect.left + 15, 0.5));
        if (balance == null && syncing) {
          final shimmerRect = tester.getRect(find.byType(BullShimmerLine));
          expect(shimmerRect.left, closeTo(cardRect.left + 15, 0.5));
        } else {
          final descRect = tester.getRect(find.text(desc));
          expect(descRect.left, closeTo(cardRect.left + 15, 0.5));
          expect(
            tester.getSemantics(find.byType(WalletCard)).label,
            contains(desc),
          );
        }
      }
      semantics.dispose();
    },
  );
}
