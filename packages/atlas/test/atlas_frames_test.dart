import 'package:silent_pages/silent_pages.dart';

import 'dart:async';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_desktop_only_frames.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/coins_frame.dart'
    show coinsSubtotal, coinsVariantId, coinsVariantOf, coinsVariantPrefix;
import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/atlas_frames.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/send_fixtures.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/receive_fixture.dart'
    show receiveBitcoinAddresses, receiveLiquidAddresses;
import 'package:atlas/frames/pages/activity_details_fixture.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:atlas/frames/pages/settings_wallet_frame.dart';
import 'package:atlas/frames/pages/sp_fixture.dart';
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:atlas/viewer/atlas_map_preview.dart';
import 'package:atlas/viewer/atlas_mnemonic_entry.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/frames/wallet_demo_history.dart';
import 'package:atlas/viewer/atlas_frame_pane.dart';
import 'package:atlas/viewer/atlas_phone_frame.dart';
import 'package:access_pages/access_pages.dart'
    show PinSettingsPage, PinUnlockPage;
import 'package:address_view_pages/address_view_pages.dart'
    show AddressDetailBalance, AddressesPage, PaymentDestinationContent;
import 'package:all_seed_view_pages/all_seed_view_pages.dart'
    show SeedViewerPage;
import 'package:ark_pages/ark_pages.dart'
    show
        ArkAccountPage,
        ArkBoardAmountPage,
        ArkClaimRecoveryPage,
        ArkExitRequestPage,
        ArkExitsPage,
        ArkInformationPage,
        ArkOperationReviewPage,
        ArkReceivePage,
        ArkSettingsPage,
        ArkUnavailablePage,
        ArkVtxosPage;
import 'package:backup_metadata_pages/backup_metadata_pages.dart'
    show BackupMetadataIntroPage;
import 'package:backups_pages/backups_pages.dart'
    show
        BackupOptionsPage,
        BackupSettingsPage,
        EncryptedVaultPage,
        PhysicalBackupPage;
import 'package:bip85_pages/bip85_pages.dart' show Bip85Page;
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show WalletFiatBalance;
import 'package:btc_map_pages/btc_map_pages.dart' show MerchantMapPage;
import 'package:bull_ui/bull_ui.dart'
    show
        BullFilterSheet,
        bullUiLocalizationsDelegates,
        BullAmountInput,
        BullAmountScope,
        BullButton,
        BullConfirmDialog,
        BullCopyField,
        BullDetailsTableItem,
        BullDropdown,
        BullFadingLinearProgress,
        BullFieldGroup,
        BullValueSheet,
        BullListRow,
        BullMultiSegmented,
        BullNotice,
        BullPickerRow,
        BullSheetContent,
        BullValueLink,
        BullQrCode,
        BullQrViewfinder,
        BullRefreshIndicator,
        BullRefreshIndicatorState,
        BullSearchBar,
        BullShortcut,
        BullShortcutBar,
        BullSpacing,
        BullSwitch,
        BullSwitchField,
        BullThemeX,
        BullTransferPairCard,
        QrScannerSurface,
        SettingsListPage,
        SettingsListRow,
        bullDateAndTime;
import 'package:coins_pages/coins_pages.dart'
    show
        CoinSelectionContent,
        CoinsEntryCard,
        CoinsEntrySubtitleText,
        CoinsFilterFacet,
        CoinsLocalizations,
        CoinsPage,
        FreezeConfirmDialog;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAcceleratePage,
        ExchangeAccountInfoPage,
        ExchangeAmountPage,
        ExchangeAppSettingsPage,
        ExchangeAuthPage,
        ExchangeAutoBuyPage,
        ExchangeDashboardPage,
        ExchangeDashboardToggleTile,
        ExchangeDefaultWalletsPage,
        ExchangeDisableSheet,
        ExchangeFundMethodsPage,
        ExchangeKycPage,
        ExchangeLandingPage,
        ExchangeLocalizations,
        ExchangeLimitIntroPage,
        ExchangeLimitOrderDetailsPage,
        ExchangeLimitOrdersRow,
        ExchangePayRecipientsPage,
        ExchangeQuoteReviewPage,
        ExchangeReferralsPage,
        ExchangeSecureFileUploadPage,
        ExchangeSecurityPage,
        ExchangeSettingsPage,
        ExchangeStatisticsPage,
        ExchangeSupportChatPage,
        ExchangeSupportLoginPage;
import 'package:fees_pages/fees_pages.dart' show FeeSourceOption, FeeSourcePage;
import 'package:label_editor_pages/label_editor_pages.dart' show LabelsPage;
import 'package:logs_pages/logs_pages.dart'
    show
        LogLine,
        LogSettingsPage,
        LogsDeleteContent,
        LogsList,
        LogsShareContent;
import 'package:network_pages/network_pages.dart'
    show
        ElectrumAddServerSheet,
        ElectrumAdvancedSheet,
        ElectrumServerListContent,
        NetworkAddServerButton,
        NetworkServerEncryptionOption,
        NetworkServerHelp,
        NetworkServerIntroduction,
        NetworkServerTile,
        NetworkServerUrlField,
        NetworkSettingsPage,
        ServiceStatusPage,
        ServiceStatusRow,
        TorPortInputSheet,
        TorSettingsPage,
        TorSettingsSheet;
import 'package:onboarding_pages/onboarding_pages.dart'
    show
        OnboardingLocalizations,
        OnboardingPhysicalRecoveryPage,
        OnboardingRecoverOptionsPage,
        OnboardingSplashPage;
import 'package:overview_pages/overview_pages.dart'
    show
        WalletCard,
        WalletDetailBalanceCard,
        WalletDetailPage,
        WalletEmptySlot,
        WalletHomePage,
        WalletHomeScaffold,
        WalletLiquidDisclosure,
        WalletPaymentActions;
import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAddressSheet,
        ReceiveAdvancedSettingsSheet,
        ReceiveAmountField,
        ReceiveAmountPage,
        ReceiveAmountRequestRow,
        ReceiveAmountRequestSheet,
        ReceiveFeesSection,
        ReceiveNetworkMethod,
        ReceiveNetworkPage,
        ReceivePayjoinTile,
        ReceiveQrPage;
import 'package:recoverbull_pages/recoverbull_pages.dart'
    show RecoverBullSettingsPage;
import 'package:scanning_pages/scanning_pages.dart'
    show NfcSessionPolling, NfcSessionSheet;
import 'package:send_pages/send_pages.dart'
    show
        BroadcastScanNfcPage,
        BroadcastScanQrPage,
        BroadcastSignedTxIssue,
        BroadcastSignedTxPage,
        BroadcastTransactionReview,
        ConsolidationPage,
        PaymentReviewPage,
        ReplaceByFeePage,
        SendAddressInput,
        SendAddressPage,
        SendDestinationKind,
        SendPaymentPage;
import 'package:settings_pages/settings_pages.dart'
    show
        BackgroundPermissionsSection,
        PayjoinAdvancedPage,
        PayjoinDisclaimerContent,
        PayjoinSettingsPage,
        PermissionConsentRow,
        PermissionsPage,
        SettingsHubPage,
        SettingsSearchPage,
        WalletDetailsPage;
import 'package:shortcuts_pages/shortcuts_pages.dart'
    show
        ShortcutsEditorEmptySlot,
        ShortcutsEditorFace,
        ShortcutsSettingsPage,
        WalletShortcutsCard,
        WalletShortcutsMoreSheet;
import 'package:signers_pages/signers_pages.dart'
    show BitBoxActionPage, LedgerActionPage, ShowPsbtPage;
import 'package:swap_pages/swap_pages.dart'
    show
        AutoSwapSettingsPage,
        SwapAdvancedOptionsContent,
        SwapAmountBelowMinimum,
        SwapAmountField,
        SwapAmountInsufficientFunds,
        SwapConfirmPage,
        SwapFeeLineKind,
        SwapLocalizations,
        SwapPage,
        SwapRescuePage,
        SwapRestorePage,
        SwapServerEditorContent,
        SwapServerTestContent,
        SwapWalletPairField,
        SwapsSettingsPage;
import 'package:transactions_pages/transactions_pages.dart'
    show
        ExportTransactionsSheet,
        TransactionDetailsFeeLine,
        TransactionDetailsFeeRow,
        TransactionDetailsIdentifierRow,
        TransactionDetailsStatusSwitcher,
        TransactionDetailsViewPage,
        TransactionHistoryDirection,
        TransactionHistoryEntryRow,
        TransactionHistoryNetwork,
        TransactionHistoryPage,
        TransactionHistoryRow,
        TransactionPaymentStatus,
        TransactionPaymentText,
        WalletHistorySyncIndicator;
import 'package:views_pages/views_pages.dart' show ViewsPage;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show
        ImportHardwareListPage,
        ImportHardwarePage,
        ImportHomePage,
        ImportMnemonicPage,
        ImportScriptTypePage,
        ImportWatchOnlyPage,
        ScanWatchOnlyPage;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/testing.dart' show bullAmountHasLabel;
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit, SendRouteArgs;
import 'package:material_ui/material_ui.dart';

import '../tool/atlas_paths.dart';
import 'refresh_frame_checks.dart';

/// Keeps the framed entries attached to real routes of the manifest.
///
/// A frame is keyed by a manifest id, so a renamed id silently loses its frame
/// and an entry without a path cannot host a nested router at all. Both are
/// static mistakes; this test reports them before the viewer is opened.
Finder _money(String label) =>
    find.byWidgetPredicate((widget) => bullAmountHasLabel(widget, label));

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Golos Text',
    )..addFont(rootBundle.load('assets/fonts/GolosText.ttf'))).load();
  });

  test('wallet fixtures only expose known non-payable addresses', () {
    final addresses = {
      for (final id in demoCoins.keys)
        for (final receive in [true, false])
          for (final address in demoAddresses(id, receive: receive))
            address.value,
    };
    // Verified against Bech32/Bech32m and Blech32/Blech32m checksums.
    expect(addresses, {
      'bc1qqyqszqgpqyqszqgpqyqszqgpqyqszqgpyfl4fq',
      'bc1qqcrqvpsxqcrqvpsxqcrqvpsxqcrqvpsxyecswq',
      'bc1qqgpqyqszqgpqyqszqgpqyqszqgpqyqsz4deszq',
      'bc1qqvpsxqcrqvpsxqcrqvpsxqcrqvpsxqcr5ac3gq',
      'bc1qpqyqszqgpqyqszqgpqyqszqgpqyqszqg23t9qq',
      'bc1qpyysjzgfpyysjzgfpyysjzgfpyysjzgftp2y2q',
      'bc1qqszqgpqyqszqgpqyqszqgpqyqszqgpqy5dl50q',
      'bc1qq5zs2pg9q5zs2pg9q5zs2pg9q5zs2pg94a749q',
      'bc1qpg9q5zs2pg9q5zs2pg9q5zs2pg9q5zs269vppq',
      'bc1qqurswpc8qurswpc8qurswpc8qurswpc89fe3yq',
      'bc1qpv9skzctpv9skzctpv9skzctpv9skzctm4dqtq',
      for (final suffix in ['q', 'p', 'r'])
        'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2$suffix',
    });
  });

  test('wallet history keeps change in Coins and receives to the wallet', () {
    final clock = DateTime.utc(2026, 12, 17);
    final transactions = demoTransactions(clock);
    final receive = transactions.singleWhere((tx) => tx.id == 'sample-receive');
    expect(receive.sats, 125000);
    expect(
      demoAddresses(
        demoBitcoinWalletId,
        receive: true,
      ).map((address) => address.value),
      contains(receive.address),
    );
    expect(
      transactions.where((tx) => tx.sats < 0).map((tx) => tx.address),
      isNot(contains(receive.address)),
    );
    expect(
      transactions.where((tx) => tx.id == 'sample-change' || tx.sats == 52000),
      isEmpty,
    );
    expect(
      demoCoins[demoBitcoinWalletId],
      contains(isA<DemoCoin>().having((coin) => coin.sats, 'sats', 52000)),
    );
  });

  AtlasEntry entryOf(String id) {
    for (final entry in atlasEntries) {
      if (entry.id == id) return entry;
    }
    fail('$id is not a manifest entry');
  }

  AtlasFrameBuilder frameOf(String id) =>
      atlasPageFrames[id] ??
      (throw StateError('$id has no page frame in this build'));

  Future<void> pumpFrame(
    WidgetTester tester,
    Widget frame, {
    AppThemeType theme = AppThemeType.light,
    Map<String, String> initialVariants = const {},
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final variants = Map.of(initialVariants);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(theme),
        localizationsDelegates: const [
          CoinsLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AtlasFixtureSelection(
              values: Map.unmodifiable(variants),
              onSelected: (entryId, value) =>
                  setState(() => variants[entryId] = value),
              child: Directory.current.absolute.path == atlasRepositoryRoot
                  ? DefaultAssetBundle(
                      bundle: _AtlasFrameAssets(),
                      child: frame,
                    )
                  : frame,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> pumpScannerTransition(WidgetTester tester) async {
    // The active viewfinder schedules frames after the route settles.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  Future<void> pumpVariant(WidgetTester tester, String id, String variant) =>
      pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {id: variant},
          onSelected: (_, _) {},
          child: frameOf(id)(entryOf(id)),
        ),
      );

  testWidgets('Activity exposes its initial loading state in Atlas', (
    tester,
  ) async {
    await pumpVariant(tester, 'activity-list', 'loading');
    final progress = find.byWidgetPredicate(
      (widget) => widget is BullFadingLinearProgress && widget.trigger,
    );
    expect(progress, findsOneWidget);
    expect(find.byType(TransactionHistoryEntryRow), findsNothing);
    final filter = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == 'Filters',
    );
    expect(tester.widget<IconButton>(filter).onPressed, isNull);
  });

  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets('KYC has the exchange scaffold in $theme', (tester) async {
      await pumpFrame(
        tester,
        frameOf('exchange-kyc')(entryOf('exchange-kyc')),
        theme: theme,
      );
      final kyc = tester.element(find.byType(ExchangeKycPage));
      final scaffold = Scaffold.maybeOf(kyc);
      expect(scaffold, isNotNull);
      expect(scaffold?.widget.extendBodyBehindAppBar, isTrue);
      final material = tester.widget<Material>(
        find
            .ancestor(
              of: find.byType(ExchangeKycPage),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, Theme.of(kyc).scaffoldBackgroundColor);
    });
  }

  testWidgets('direct exchange settings Back returns to settings', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('exchange-settings')(entryOf('exchange-settings')),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-hub').path);
  });

  testWidgets('exchange settings Back returns to the hub when opened there', (
    tester,
  ) async {
    const id = 'settings-hub';
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: const {id: 'signed-in'},
        onSelected: (_, _) {},
        child: frameOf(id)(entryOf(id)),
      ),
    );
    await tester.tap(find.text('Exchange'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('exchange-access').path);
    expect(find.text('Maya Finch'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-hub').path);
  });

  testWidgets('exchange security supports available and unavailable states', (
    tester,
  ) async {
    final entry = entryOf('exchange-security');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    expect(
      tester
          .widget<ExchangeSecurityPage>(find.byType(ExchangeSecurityPage))
          .available,
      isTrue,
    );
    await tester.tap(find.text('Available'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unavailable').last);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ExchangeSecurityPage>(find.byType(ExchangeSecurityPage))
          .available,
      isFalse,
    );
    expect(
      find.text('This feature is unavailable on the selected network.'),
      findsOneWidget,
    );
  });

  testWidgets('exchange preferences offers the app options in order', (
    tester,
  ) async {
    final entry = entryOf('exchange-app-settings');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final page = tester.widget<ExchangeAppSettingsPage>(
      find.byType(ExchangeAppSettingsPage),
    );
    expect(page.languages.map((item) => item.value), ['EN', 'FR', 'ES', 'IT']);
    expect(page.currencies.map((item) => item.value), [
      'USD',
      'CAD',
      'CRC',
      'EUR',
      'MXN',
      'ARS',
      'COP',
    ]);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    for (final label in ['English', 'French', 'Spanish', 'Italian']) {
      expect(find.text(label, skipOffstage: false), findsWidgets);
    }
    await tester.tap(find.text('French').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CAD'));
    await tester.pumpAndSettle();
    for (final label in ['USD', 'CAD', 'CRC', 'EUR', 'MXN', 'ARS', 'COP']) {
      expect(find.text(label, skipOffstage: false), findsWidgets);
    }
  });

  for (final id in [
    'activity-list',
    'activity-exchange',
    'accounts-coins',
    'ark-exits',
    'exchange-dashboard',
    'activity-pending',
    'activity-transaction',
    'settings-service-status',
    'settings-logs',
    'settings-electrum',
    'settings-mempool',
  ]) {
    testWidgets('$id pins one animated progress line to the top bar', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(top: 24);
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      final indicator = tester.state<BullRefreshIndicatorState>(
        find.byType(BullRefreshIndicator),
      );
      final shown = indicator.show();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));

      final lines = find.byType(LinearProgressIndicator).evaluate().where((
        element,
      ) {
        final fade = element.findAncestorWidgetOfExactType<FadeTransition>();
        return fade == null || fade.opacity.value > 0;
      });
      expect(lines, hasLength(1));
      final line = find.byElementPredicate(
        (element) => element == lines.single,
      );
      final mark = find.byKey(const ValueKey('bull-refresh-cubes'));
      expect(mark, findsOneWidget);
      expect(
        tester.getTopLeft(line).dy,
        closeTo(refreshChromeBottom(tester), .01),
      );
      expect(tester.getSize(line), const Size(390, 3));
      final bar = tester.widget<LinearProgressIndicator>(line);
      expect(bar.value, isNull);
      expect(bar.color, AppColors.light.primary);
      expect(bar.backgroundColor, AppColors.light.surfaceContainerHighest);
      final paint = find.descendant(
        of: line,
        matching: find.byType(CustomPaint),
      );
      final first = tester.widget<CustomPaint>(paint).painter;
      if (first == null) fail('Expected the SDK progress painter');
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        tester.getTopLeft(line).dy,
        closeTo(refreshChromeBottom(tester), .01),
      );
      expect(
        tester.widget<CustomPaint>(paint).painter?.shouldRepaint(first),
        isTrue,
      );

      await tester.pumpAndSettle();
      await shown;
    });
  }

  for (final id in [
    'accounts-wallet',
    'tools-sp-wallet-detail',
    'ark-account',
  ]) {
    testWidgets('$id refreshes with the mark but no top bar line', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(top: 24);
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      if (id == 'accounts-wallet') await tester.pumpAndSettle();
      final indicator = tester.state<BullRefreshIndicatorState>(
        find.byType(BullRefreshIndicator),
      );
      final shown = indicator.show();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));

      final lines = find.byType(LinearProgressIndicator).evaluate().where((
        element,
      ) {
        // A page's own progress (header validation, history sync) stays.
        if (element
                .findAncestorWidgetOfExactType<WalletHistorySyncIndicator>() !=
            null) {
          return false;
        }
        final fade = element.findAncestorWidgetOfExactType<FadeTransition>();
        return fade == null || fade.opacity.value > 0;
      });
      expect(lines, isEmpty);
      expect(find.byKey(const ValueKey('bull-refresh-progress')), findsNothing);
      expect(find.byKey(const ValueKey('bull-refresh-cubes')), findsOneWidget);

      await tester.pumpAndSettle();
      await shown;
    });
  }

  testWidgets('wallet home pull clears the shortcuts card shadow', (
    tester,
  ) async {
    const id = 'home-wallet';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final drag = await tester.startGesture(const Offset(190, 380));
    await drag.moveBy(const Offset(0, 24));
    for (var i = 0; i < 20; i++) {
      await drag.moveBy(const Offset(0, 4));
      await tester.pump(const Duration(milliseconds: 12));
    }
    final mark = find.byKey(const ValueKey('bull-refresh-cubes'));
    final card = find.byType(BullShortcutBar);
    expect(find.byKey(const ValueKey('bull-refresh-progress')), findsNothing);
    expect(
      tester.getTopLeft(mark).dy,
      greaterThan(tester.getBottomLeft(card).dy + 6),
    );
    await drag.cancel();
    await tester.pumpAndSettle();
  });

  test('every page frame is keyed by a manifest route with a path', () {
    expect(
      atlasPageFrames,
      isNotEmpty,
      reason: 'The web tier renders whatever this map holds.',
    );
    for (final id in atlasPageFrames.keys) {
      final entry = entryOf(id);
      expect(entry.kind, 'route', reason: '$id must be a route entry');
      expect(entry.path, isNotNull, reason: '$id has no path to frame');
      expect(
        entry.status,
        isNot('excluded'),
        reason: '$id is excluded: an excluded entry never renders a frame',
      );
    }
  });

  test('the desktop-only frames are exactly the ones listed for the hint', () {
    final desktopOnly = atlasFrames.keys
        .where((id) => !atlasPageFrames.containsKey(id))
        .toSet();
    expect(
      atlasDesktopOnlyFrameIds,
      desktopOnly,
      reason:
          'The placeholder on the web build names `make atlas-run` only for '
          'these ids, so the list must match what the desktop tier adds.',
    );
  });

  test('the desktop tier keeps every page frame', () {
    expect(atlasFrames.keys, containsAll(atlasPageFrames.keys));
    expect(atlasFrames, contains('home-wallet'));
    expect(
      atlasHasDesktopFrames,
      isTrue,
      reason: 'This test runs on the VM, which loads the desktop tier.',
    );
  });

  test('a frame is only reachable through its manifest entry', () {
    for (final id in atlasFrames.keys) {
      expect(
        atlasEntries.map((entry) => entry.id),
        contains(id),
        reason: '$id is framed but no manifest entry declares it',
      );
    }
  });

  // What each page frame must put in the phone, so a frame that renders an
  // empty box still fails.
  final framedPage = <String, Type>{
    'ark-root': ArkSettingsPage,
    'ark-account': ArkAccountPage,
    'ark-board': ArkBoardAmountPage,
    'ark-claim-recovery': ArkUnavailablePage,
    'ark-exit-request': ArkExitRequestPage,
    'ark-exits': ArkExitsPage,
    'ark-info': ArkInformationPage,
    'ark-pay': SendPaymentPage,
    'ark-receive': ArkReceivePage,
    'ark-review': ArkOperationReviewPage,
    'ark-unavailable': ArkUnavailablePage,
    'ark-vtxos': ArkVtxosPage,
    'accounts-coins': CoinsPage,
    'accounts-wallet': WalletDetailPage,
    'activity-list': TransactionHistoryPage,
    'activity-pending': TransactionDetailsViewPage,
    'activity-transaction': TransactionDetailsViewPage,
    'activity-order': TransactionDetailsViewPage,
    'activity-order-swap': TransactionDetailsViewPage,
    'activity-payjoin': TransactionDetailsViewPage,
    'activity-payjoin-tx': TransactionDetailsViewPage,
    'home-wallet': WalletHomePage,
    'start-app-unlock': PinUnlockPage,
    'start-pin-settings': PinSettingsPage,
    'start-splash': OnboardingSplashPage,
    'settings-hub': SettingsHubPage,
    'backup-options': BackupOptionsPage,
    'backup-data-backup': BackupMetadataIntroPage,
    'backup-recoverbull': RecoverBullSettingsPage,
    'signers-bitbox-import': BitBoxActionPage,
    'signers-bitbox-sign': BitBoxActionPage,
    'signers-bitbox-verify': BitBoxActionPage,
    'signers-ledger-import': LedgerActionPage,
    'signers-ledger-sign': LedgerActionPage,
    'signers-ledger-verify': LedgerActionPage,
    'signers-show-psbt': ShowPsbtPage,
    'receive-bitcoin': ReceiveQrPage,
    'receive-lightning': ReceiveAmountPage,
    'receive-lightning-amount': ReceiveAmountPage,
    'receive-lightning-qr': ReceiveQrPage,
    'receive-liquid': ReceiveQrPage,
    'send-broadcast': BroadcastSignedTxPage,
    'send-broadcast-scan-nfc': BroadcastScanNfcPage,
    'send-broadcast-scan-qr': BroadcastScanQrPage,
    'send-consolidation': ConsolidationPage,
    'send-payment': SendPaymentPage,
    'send-replace-by-fee': ReplaceByFeePage,
    'import-coldcard-mk4': ImportHardwarePage,
    'import-coldcard-q': ImportHardwarePage,
    'import-hardware': ImportHardwareListPage,
    'import-home': ImportHomePage,
    'import-jade': ImportHardwarePage,
    'import-keystone': ImportHardwarePage,
    'import-krux': ImportHardwarePage,
    'import-mnemonic': ImportMnemonicPage,
    'import-passport': ImportHardwarePage,
    'import-script-type': ImportScriptTypePage,
    'import-seedsigner': ImportHardwarePage,
    'import-specter': ImportHardwarePage,
    'import-watch-only': ImportWatchOnlyPage,
    'import-watch-only-scan': ScanWatchOnlyPage,
    'settings-app': SettingsListPage,
    'settings-about': SettingsListPage,
    'settings-danger-zone': SettingsListPage,
    'settings-electrum': NetworkSettingsPage,
    'settings-logs': LogSettingsPage,
    'settings-mempool': NetworkSettingsPage,
    'settings-payjoin-advanced': PayjoinAdvancedPage,
    'settings-payjoin': PayjoinSettingsPage,
    'settings-permissions': PermissionsPage,
    'settings-shortcuts': ShortcutsSettingsPage,
    'settings-search': SettingsSearchPage,
    'settings-service-status': ServiceStatusPage,
    'settings-tor': TorSettingsPage,
    'settings-wallet': SettingsListPage,
    'tools-sp-coins': SpCoinsPage,
    'tools-sp-header-validation': SpHeaderValidationPage,
    'tools-sp-receive': SpReceivePage,
    'tools-sp-scan': SpScanPage,
    'tools-sp-settings': SpSettingsPage,
    'tools-sp-setup': SpSetupPage,
    'tools-sp-transaction': SpTransactionPage,
    'tools-sp-wallet-detail': SpWalletDetailPage,
    'move-swap': SwapPage,
    'move-swap-confirm': SwapConfirmPage,
    'activity-swap': TransactionDetailsStatusSwitcher,
    'move-swap-settings': SwapsSettingsPage,
    'move-swap-rescue': SwapRescuePage,
    'move-swap-restore': SwapRestorePage,
    'move-autoswap': AutoSwapSettingsPage,
    'exchange-buy-accelerate': ExchangeAcceleratePage,
    'exchange-access': ExchangeSettingsPage,
    'exchange-account': ExchangeSettingsPage,
    'exchange-account-info': ExchangeAccountInfoPage,
    'exchange-app-settings': ExchangeAppSettingsPage,
    'exchange-auth': ExchangeAuthPage,
    'exchange-auto-buy': ExchangeAutoBuyPage,
    'exchange-buy': ExchangeAmountPage,
    'exchange-dashboard': ExchangeDashboardPage,
    'exchange-dca': ExchangeAmountPage,
    'exchange-default-wallets': ExchangeDefaultWalletsPage,
    'exchange-fund': ExchangeFundMethodsPage<String>,
    'exchange-kyc': ExchangeKycPage,
    'exchange-landing': ExchangeLandingPage,
    'exchange-limit-create': ExchangeLimitIntroPage,
    'exchange-limit-details': ExchangeLimitOrderDetailsPage,
    'exchange-pay': ExchangePayRecipientsPage,
    'exchange-referrals': ExchangeReferralsPage,
    'exchange-secure-upload': ExchangeSecureFileUploadPage,
    'exchange-security': ExchangeSecurityPage,
    'exchange-sell': ExchangeAmountPage,
    'exchange-settings': ExchangeSettingsPage,
    'exchange-statistics': ExchangeStatisticsPage,
    'exchange-support-chat': ExchangeSupportLoginPage,
    'exchange-withdraw': ExchangeAmountPage,
    'backup-settings': BackupSettingsPage,
    'backup-encrypted-vault': EncryptedVaultPage,
    'backup-seed-viewer': SeedViewerPage,
    'backup-physical-test': PhysicalBackupPage,
    'tools-bip85': Bip85Page,
    'tools-fee-source': FeeSourcePage,
    'tools-labels': LabelsPage,
    'tools-map': MerchantMapPage,
    'tools-views': ViewsPage,
    'start-onboarding': OnboardingSplashPage,
    'start-physical-recovery': OnboardingPhysicalRecoveryPage,
    'start-recover-options': OnboardingRecoverOptionsPage,
    'accounts-settings-wallet': WalletDetailsPage,
    'accounts-addresses': AddressesPage,
    'activity-exchange': TransactionHistoryPage,
    'activity-export': TransactionHistoryPage,
  };

  const accessPaths = {
    'start-onboarding': '/onboarding',
    'start-physical-recovery': '/onboarding/recover-from-physical',
    'start-recover-options': '/onboarding/recover-options',
    'accounts-settings-wallet': '/settings/wallet-details/atlas-savings',
    'accounts-addresses': '/settings/wallet-details/atlas-savings/addresses',
    'activity-exchange': '/transactions/exchange',
    'activity-export': '/transactions/export',
    'activity-pending': '/transaction-pending',
    'activity-transaction': '/transaction/0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    'activity-order': '/transaction/order/atlas-order',
    'activity-order-swap': '/transaction/order-swap/atlas-order-swap',
    'activity-payjoin': '/transaction/payjoin/atlas-payjoin',
    'activity-payjoin-tx': '/transaction/payjoin/tx/0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    'exchange-buy-accelerate': '/buy/demo-order-1/accelerate',
    'exchange-limit-details': '/limit-orders/atlas-limit-order',
    'backup-data-backup': '/settings/backup-settings/data-backup',
    'backup-encrypted-vault': '/settings/backup-settings/encrypted-vault',
    'backup-recoverbull': '/recoverbull-flows',
    'signers-bitbox-import': '/bitbox-import',
    'signers-bitbox-sign': '/bitbox-sign-transaction',
    'signers-bitbox-verify': '/bitbox-verify-address',
    'signers-ledger-import': '/ledger-import',
    'signers-ledger-sign': '/ledger-sign-transaction',
    'signers-ledger-verify': '/ledger-verify-address',
    'signers-show-psbt': '/show-psbt',
    'tools-views': '/views',
  };

  for (final MapEntry(key: id, value: build) in atlasPageFrames.entries) {
    testWidgets('$id renders its page without the app bootstrap', (
      tester,
    ) async {
      await pumpFrame(tester, build(entryOf(id)));
      if (const {
        'accounts-wallet',
        'tools-sp-coins',
        'tools-sp-header-validation',
        'tools-sp-receive',
        'tools-sp-scan',
        'tools-sp-transaction',
        'move-swap',
        'move-swap-confirm',
      }.contains(id)) {
        await tester.pumpAndSettle();
      }

      final page = framedPage[id];
      expect(page, isNotNull, reason: '$id has no page to assert');
      if (page == null) return;
      expect(find.byType(page), findsOneWidget);
      if (id.startsWith('ark-')) {
        expect(_location(tester), entryOf(id).path);
      }
      if (id.startsWith('import-')) {
        expect(_location(tester), entryOf(id).path);
      }
      if (id.startsWith('exchange-')) {
        expect(_location(tester), accessPaths[id] ?? entryOf(id).path);
      }
      if (id.startsWith('tools-sp-') ||
          id.startsWith('move-') ||
          (id.startsWith('settings-') && id != 'settings-hub')) {
        expect(_location(tester), entryOf(id).path);
      }
      if (accessPaths[id] case final path?) expect(_location(tester), path);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('BitBox verify walks its registered stages from the page', (
    tester,
  ) async {
    const id = 'signers-bitbox-verify';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    expect(find.byType(BitBoxActionPage), findsOneWidget);
    expect(find.text('CONNECT YOUR BITBOX DEVICE'), findsOneWidget);
    expect(find.text('Scanning for Devices'), findsNothing);

    await tester.tap(find.widgetWithText(BullButton, 'VERIFY ADDRESS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Scanning for Devices'), findsOneWidget);
    expect(_location(tester), '/bitbox-verify-address');
    expect(tester.takeException(), isNull);

    for (final (variant, text) in [
      ('pairing', 'DEMO 0000'),
      ('address-verification', 'ADDRESS TO VERIFY:'),
      ('success', 'Address Verified Successfully'),
    ]) {
      await pumpVariant(tester, id, variant);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(text), findsOneWidget, reason: variant);
    }
  });

  testWidgets('a refused permission is left from the page and starts over', (
    tester,
  ) async {
    const id = 'signers-bitbox-sign';
    await pumpFrame(
      tester,
      frameOf(id)(entryOf(id)),
      initialVariants: const {id: 'error-permission-denied'},
    );
    expect(find.text('MANAGE APP PERMISSIONS'), findsOneWidget);
    expect(find.text('TRY AGAIN'), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'START SIGNING'), findsNothing);

    // Atlas simulates the user's return from system Settings.
    await tester.tap(find.text('MANAGE APP PERMISSIONS'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.widgetWithText(BullButton, 'START SIGNING'), findsOneWidget);
    expect(find.text('MANAGE APP PERMISSIONS'), findsNothing);
    expect(find.text('TRY AGAIN'), findsNothing);
    expect(_location(tester), '/bitbox-sign-transaction');

    await tester.tap(find.widgetWithText(BullButton, 'START SIGNING'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Scanning for Devices'), findsOneWidget);
  });

  testWidgets('a failed BitBox scan restarts from Try Again', (tester) async {
    const id = 'signers-bitbox-verify';
    await pumpFrame(
      tester,
      frameOf(id)(entryOf(id)),
      initialVariants: const {id: 'error'},
    );
    expect(find.text('Verify Address on BitBox Failed'), findsOneWidget);
    await tester.tap(find.text('TRY AGAIN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Verify Address on BitBox Failed'), findsNothing);
    expect(find.widgetWithText(BullButton, 'VERIFY ADDRESS'), findsOneWidget);
  });

  testWidgets('Ledger import selects the wallet type through the page', (
    tester,
  ) async {
    const id = 'signers-ledger-import';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    expect(find.byType(LedgerActionPage), findsOneWidget);
    BullPickerRow row(String title) =>
        tester.widget<BullPickerRow>(find.widgetWithText(BullPickerRow, title));
    expect(row('Segwit (BIP84)').selected, isTrue);
    expect(row('Legacy (BIP44)').selected, isFalse);

    await tester.tap(find.text('Legacy (BIP44)'));
    await tester.pumpAndSettle();
    expect(row('Legacy (BIP44)').selected, isTrue);
    expect(row('Segwit (BIP84)').selected, isFalse);

    await tester.tap(find.widgetWithText(BullButton, 'START IMPORT'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Scanning for Devices'), findsOneWidget);
    expect(find.byType(BullPickerRow), findsNothing);
    expect(_location(tester), '/ledger-import');
  });

  testWidgets('Ledger names its device and explains a blocked Bluetooth', (
    tester,
  ) async {
    const id = 'signers-ledger-verify';
    await pumpVariant(tester, id, 'connecting');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Connecting to Nano X'), findsOneWidget);

    await pumpVariant(tester, id, 'processing');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('ADDRESS TO VERIFY:'), findsOneWidget);

    await pumpVariant(tester, id, 'error-bluetooth-off');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(BullNotice), findsOneWidget);
    expect(find.text('TRY AGAIN'), findsOneWidget);

    await tester.tap(find.text('Need Help?'));
    await tester.pumpAndSettle();
    expect(find.text('Ledger Troubleshooting'), findsOneWidget);
  });

  testWidgets('PSBT handoff frames a Coldcard Q with its QR, NFC and guide', (
    tester,
  ) async {
    const id = 'signers-show-psbt';
    final semantics = tester.ensureSemantics();
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    expect(find.byType(ShowPsbtPage), findsOneWidget);
    expect(find.byType(BullQrCode), findsOneWidget);
    expect(find.bySemanticsLabel('QR Code'), findsOneWidget);
    expect(find.text('SIGN VIA NFC'), findsOneWidget);
    expect(find.text('INSTRUCTIONS'), findsOneWidget);
    expect(find.text("I'M DONE"), findsOneWidget);

    for (final label in ['SIGN VIA NFC', 'INSTRUCTIONS']) {
      await tester.tap(find.text(label));
      await tester.pump();
      expect(find.text('Not available in this preview'), findsOneWidget);
      expect(_location(tester), '/show-psbt');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }
    semantics.dispose();
  });

  testWidgets('PSBT handoff frames a QR signer without NFC', (tester) async {
    const id = 'signers-show-psbt';
    await pumpVariant(tester, id, 'jade');
    expect(find.byType(BullQrCode), findsOneWidget);
    expect(find.text('SIGN VIA NFC'), findsNothing);
    expect(find.text('INSTRUCTIONS'), findsOneWidget);

    await pumpVariant(tester, id, 'no-device');
    expect(find.byType(BullQrCode), findsNothing);
    expect(find.text('INSTRUCTIONS'), findsNothing);
    expect(find.text("I'M DONE"), findsOneWidget);
  });

  testWidgets('Ark settings links to the wallet and its receive page', (
    tester,
  ) async {
    final root = entryOf('ark-root');
    await pumpFrame(tester, frameOf(root.id)(root));
    await tester.tap(find.text('Ark wallet'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/ark/account');
    expect(find.byType(ArkAccountPage), findsOneWidget);

    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/ark/receive');
    expect(find.byType(ArkReceivePage), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/ark/account');
  });

  testWidgets('claim recovery shows the mounted unavailable screen', (
    tester,
  ) async {
    final entry = entryOf('ark-claim-recovery');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(
      find.text('This Ark action is unavailable in this build.'),
      findsOne,
    );
    expect(find.byType(ArkClaimRecoveryPage), findsNothing);
    expect(_location(tester), entry.path);
  });

  const backupToolFixtures = {
    'backup-settings': 'MONEY BACKUP',
    'backup-encrypted-vault': 'Create Vault',
    'backup-seed-viewer': 'SHOW SEEDS',
    'backup-physical-test': 'Store it somewhere safe.',
    'tools-bip85': 'NEXT HEX',
    'tools-fee-source': 'Mempool',
    'tools-labels': 'Import labels',
    'tools-map': 'Search places',
  };

  testWidgets(
    'a pending transaction switches to Status and back to its facts',
    (tester) async {
      final entry = entryOf('activity-pending');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      expect(find.text('Secure Bitcoin'), findsOneWidget);
      expect(find.text('Pending in the mempool'), findsOneWidget);
      expect(find.text('Waiting for the transaction'), findsOneWidget);

      await tester.tap(find.text('STATUS'));
      await tester.pump();
      expect(find.byType(TransactionPaymentStatus), findsOneWidget);

      await tester.tap(find.text('DETAILS'));
      await tester.pump();
      expect(find.text('Secure Bitcoin'), findsOneWidget);
      expect(_location(tester), entry.path);
    },
  );
  for (final MapEntry(key: id, value: fixtureText)
      in backupToolFixtures.entries) {
    testWidgets('$id shows its offline fixture at the manifest path', (
      tester,
    ) async {
      final entry = entryOf(id);
      await pumpFrame(tester, frameOf(id)(entry));
      expect(find.text(fixtureText), findsOneWidget);
      expect(_location(tester), entry.path);
    });
  }

  testWidgets('the map frame mounts the page with platform stand-ins', (
    tester,
  ) async {
    const id = 'tools-map';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    expect(find.byType(MerchantMapPage), findsOneWidget);
    expect(find.byType(AtlasMapPreview), findsOneWidget);
    expect(find.byType(AtlasMerchantSheetPreview), findsOneWidget);
    final search = find.descendant(
      of: find.byType(AtlasMerchantSheetPreview),
      matching: find.byType(BullSearchBar),
    );
    final input = find.descendant(of: search, matching: find.byType(TextField));
    final field = tester.widget<TextField>(input);
    expect(field.enabled, isNot(false));
    expect(field.readOnly, isFalse);
    expect(
      field.decoration?.fillColor,
      tester.element(input).bull.cardBackground,
    );
    await tester.enterText(input, 'Coffee');
    await tester.pump();
    expect(tester.widget<TextField>(input).controller?.text, 'Coffee');
  });

  const backupSettingsLinks = {
    'Recovery phrase': 'backup-options',
    'Encrypted vault': 'backup-encrypted-vault',
    'Metadata': 'backup-data-backup',
    'Labels': 'tools-labels',
    'Transactions': 'activity-export',
  };
  for (final MapEntry(key: label, value: target)
      in backupSettingsLinks.entries) {
    testWidgets('backup settings opens $target and back restores backup', (
      tester,
    ) async {
      final entry = entryOf('backup-settings');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      final row = find.text(label);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();

      final path = entryOf(target).path;
      if (atlasPageFrames.containsKey(target)) {
        expect(_location(tester), path);
        if (target == 'activity-export') {
          expect(find.byType(ExportTransactionsSheet), findsOneWidget);
          await tester.tap(find.bySemanticsLabel('Start date'));
          await tester.pumpAndSettle();
          expect(find.byType(CalendarDatePicker), findsOneWidget);
          await tester.tap(find.text('OK'));
          await tester.pumpAndSettle();
          expect(find.text('Any'), findsOneWidget);
          await tester.tap(
            find.byWidgetPredicate(
              (w) => w is BullButton && w.label == 'Export CSV',
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byTooltip('Export CSV'), findsNothing);
        }
        await tester.tap(find.byTooltip('Back'));
      } else {
        expect(find.text(path ?? ''), findsOneWidget);
        await tester.tap(find.text('Back'));
      }
      await tester.pumpAndSettle();
      expect(_location(tester), entry.path);
    });
  }

  testWidgets('the seed warning closes without revealing any content', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final entry = entryOf('backup-seed-viewer');
      await pumpFrame(tester, frameOf(entry.id)(entry));

      final reveal = find.bySemanticsLabel('Show Seeds');
      await tester.tap(reveal);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Security Warning'), findsOneWidget);
      await tester.tap(find.text('I UNDERSTAND'));
      await tester.pumpAndSettle();
      expect(reveal, findsOneWidget);
      expect(find.bySemanticsLabel('Security Warning'), findsNothing);
      expect(
        tester
            .widget<SeedViewerPage>(find.byType(SeedViewerPage))
            .revealedContent,
        isNull,
      );
      expect(_location(tester), entry.path);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('map back pops inside the phone', (tester) async {
    final entry = entryOf('settings-hub');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final context = tester.element(find.byType(SettingsHubPage));
    // Exercise a phone stack without adding a shortcut to the settings UI.
    AtlasLink.open(context, 'tools-map');
    await tester.pumpAndSettle();
    expect(find.byType(MerchantMapPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
  });

  testWidgets('wallet fee source changes only the fixture and can pop', (
    tester,
  ) async {
    final entry = entryOf('settings-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(find.text('Mempool'), findsOneWidget);
    await tester.tap(find.text('Fee estimates'));
    await tester.pumpAndSettle();
    expect(find.byType(FeeSourcePage), findsOneWidget);
    await tester.tap(find.text('Electrum'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FeeSourcePage>(find.byType(FeeSourcePage))
          .options
          .singleWhere((option) => option.selected)
          .option,
      FeeSourceOption.electrum,
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    expect(find.text('Electrum'), findsOneWidget);
  });

  for (final (source, label, id, back) in [
    (
      'tools-sp-wallet-detail',
      'Coins',
      'tools-sp-coins',
      'tools-sp-wallet-detail',
    ),
    ('tools-sp-settings', 'Scan', 'tools-sp-scan', 'tools-sp-settings'),
    (
      'tools-sp-settings',
      'Header validation',
      'tools-sp-header-validation',
      'tools-sp-settings',
    ),
  ]) {
    testWidgets('Silent Payments $source opens $label and returns', (
      tester,
    ) async {
      await pumpFrame(tester, frameOf(source)(entryOf(source)));
      final action = find.text(label);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(id).path);
      if (id == 'tools-sp-coins') {
        expect(find.text('16,000 SATS', findRichText: true), findsOneWidget);
        expect(find.text('42,000 SATS', findRichText: true), findsOneWidget);
        for (final payment in spDemoPayments) {
          expect(
            find.text(
              '0000000000…${payment.id.substring(payment.id.length - 6)}:0 · Block ${payment.height}',
            ),
            findsOneWidget,
          );
        }
      }

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(back).path);
    });
  }

  testWidgets('Silent Payments Send opens its real address mode', (
    tester,
  ) async {
    final wallet = entryOf('tools-sp-wallet-detail');
    await pumpFrame(tester, frameOf(wallet.id)(wallet));
    await tester.tap(find.text('Syncing headers'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-header-validation');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), wallet.path);

    await tester.tap(find.byTooltip('Silent Payments Wallet Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-scan');
    expect(find.byType(SpScanStartSection), findsNothing);
    expect(find.byType(SpScanStatusSection), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), wallet.path);

    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-receive');
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), wallet.path);

    final send = find.widgetWithText(BullButton, 'SEND');
    expect(tester.widget<BullButton>(send).disabled, isFalse);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(_location(tester), '/send');
    final address = find.byType(SendAddressPage);
    expect(address, findsOneWidget);
    final args = GoRouterState.of(tester.element(address)).extra;
    expect(
      args,
      isA<SendRouteArgs<DemoWallet>>().having(
        (args) => args.isSpMode,
        'Silent mode',
        isTrue,
      ),
    );
    expect(find.byType(PaymentReviewPage), findsNothing);
  });

  testWidgets('direct Silent Payments settings returns to wallet home', (
    tester,
  ) async {
    final settings = entryOf('tools-sp-settings');
    await pumpFrame(tester, frameOf(settings.id)(settings));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('Silent Payments shares automatic scanning across routes', (
    tester,
  ) async {
    final wallet = entryOf('tools-sp-wallet-detail');
    await pumpFrame(tester, frameOf(wallet.id)(wallet));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final settings = find.byTooltip('Silent Payments Wallet Settings');
    final back = find.byTooltip('Back');
    for (final enabled in [true, false]) {
      await tap(settings);
      final toggle = find.byType(Switch);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      if (!enabled) await tap(toggle);
      await tap(back);
      final nudge = find.byType(SpScanNudgeCard);
      expect(nudge, enabled ? findsNothing : findsOneWidget);
      if (!enabled) {
        expect(find.text('Last scanned 8 hours ago'), findsOneWidget);
        await tap(find.descendant(of: nudge, matching: find.text('Scan')));
        expect(_location(tester), wallet.path);
      }
      await tap(find.text('RECEIVE'));
      expect(
        find.text(
          enabled ? 'Automatic scanning is on' : 'Manual scan required',
        ),
        findsOneWidget,
      );
      await tap(find.byTooltip('Close'));
      await tap(settings);
      await tap(find.text('Scan'));
      expect(
        tester.widget<SpScanPage>(find.byType(SpScanPage)).autoScanEnabled,
        enabled,
      );
      await tap(back);
      await tap(back);
    }
    await tap(settings);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets(
    'Silent Payments transaction verification returns to the originating page',
    (tester) async {
      final wallet = entryOf('tools-sp-wallet-detail');
      await pumpFrame(tester, frameOf(wallet.id)(wallet));
      await tester.tap(find.byTooltip('Silent Payments Wallet Settings'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-settings');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      final validation = find.widgetWithText(TextButton, 'Verifying');
      await tester.ensureVisible(validation);
      await tester.tap(validation);
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-header-validation');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), wallet.path);

      final payment = find.byKey(ValueKey(spDemoPayments.first.id));
      await tester.ensureVisible(payment);
      await tester.tap(payment);
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-transaction-details');
      await tester.tap(find.text('Verifying'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-header-validation');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-transaction-details');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), wallet.path);
    },
  );

  testWidgets('Silent Payments history and detail use the same payments', (
    tester,
  ) async {
    final wallet = entryOf('tools-sp-wallet-detail');
    await pumpFrame(tester, frameOf(wallet.id)(wallet));
    final page = find.byType(SpWalletDetailPage);
    final demo = AtlasWalletScope.of(tester.element(page));
    for (final payment in spDemoPayments) {
      final date = spDemoPaymentDate(payment, demo.clock);
      final history = tester.widget<SpWalletDetailPage>(page);
      final group = history.historyByDay.entries.singleWhere(
        (entry) => entry.value.any((row) => row.id == payment.id),
      );
      if (date == null) {
        expect(group.key, history.verifyingGroupKey);
        expect(find.text('VERIFYING'), findsOneWidget);
      } else {
        expect(group.key, DateUtils.dateOnly(date).millisecondsSinceEpoch);
      }
      final row = find.byKey(ValueKey(payment.id));
      await tester.ensureVisible(row);
      expect(
        find.widgetWithText(
          TextButton,
          date == null ? 'Verifying' : '2 hours ago (Verifying)',
        ),
        findsOneWidget,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      final detail = tester.widget<SpTransactionPage>(
        find.byType(SpTransactionPage),
      );
      expect(detail.txId, payment.id);
      expect(detail.fiat, demoWalletQuote(payment.sats, demo.currency));
      expect(detail.blockHeight, payment.height);
      expect(find.text('${payment.height}'), findsOneWidget);
      if (date == null) {
        expect(detail.timestamp, isNull);
        expect(find.text('Date'), findsNothing);
      } else {
        expect(detail.timestamp, date);
        expect(find.text('Date'), findsOneWidget);
        expect(
          find.text(
            bullDateAndTime(
              tester.element(find.byType(SpTransactionPage)),
              date,
            ),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Silent Payments settings open mainnet header progress', (
    tester,
  ) async {
    final wallet = entryOf('tools-sp-wallet-detail');
    await pumpFrame(tester, frameOf(wallet.id)(wallet));
    await tester.tap(find.byTooltip('Silent Payments Wallet Settings'));
    await tester.pumpAndSettle();
    final row = find.text('Header validation');
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final page = tester.widget<SpHeaderValidationPage>(
      find.byType(SpHeaderValidationPage),
    );
    final current = page.currentBlock;
    final tip = page.totalBlock;
    if (current == null || tip == null) {
      fail('Expected header validation block bounds');
    }
    const checkpoint = 969696;
    expect(current, greaterThan(checkpoint));
    expect(current, lessThan(tip));
    expect(
      page.progress,
      closeTo((current - checkpoint) / (tip - checkpoint), 0.0001),
    );
    expect(find.text('Block $current / $tip'), findsOneWidget);
    expect(find.text('${(page.progress * 100).round()}%'), findsOneWidget);
  });

  testWidgets('Silent Payments setup chooses the real success destination', (
    tester,
  ) async {
    final setup = entryOf('tools-sp-setup');
    await pumpFrame(tester, frameOf(setup.id)(setup));
    await tester.ensureVisible(find.text('CREATE'));
    await tester.tap(find.text('CREATE'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
    expect(
      GoRouter.of(tester.element(find.byType(WalletHomePage))).canPop(),
      isFalse,
    );
  });

  testWidgets('Silent Payments restored wallet scans with the wallet beneath', (
    tester,
  ) async {
    final setup = entryOf('tools-sp-setup');
    await pumpFrame(tester, frameOf(setup.id)(setup));
    await tester.pumpAndSettle();
    final existing = find.text('Import existing wallet');
    await tester.ensureVisible(existing);
    await tester.tap(existing);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('CREATE'));
    await tester.tap(find.text('CREATE'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-scan');
    final start = tester.widget<SpScanStartSection>(
      find.byType(SpScanStartSection),
    );
    expect(start.minBirthday, 709632);
    expect(
      spScanStartTicks(
        loc: SilentLocalizations.of(
          tester.element(find.byType(SpScanStartSection)),
        ),
        tip: start.tip,
        minBirthday: start.minBirthday,
        blocksPerDay: start.blocksPerDay,
      ),
      [
        (label: 'Earliest', height: 709632),
        (label: '1 year', height: start.tip - 365 * 144),
        for (var months = 6; months >= 1; months--)
          (
            label: '$months ${months == 1 ? 'month' : 'months'}',
            height: start.tip - months * 30 * 144,
          ),
        for (var weeks = 3; weeks >= 1; weeks--)
          (
            label: '$weeks ${weeks == 1 ? 'week' : 'weeks'}',
            height: start.tip - weeks * 7 * 144,
          ),
      ],
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-wallet-detail');
    final coins = find.text('Coins');
    await tester.ensureVisible(coins);
    await tester.tap(coins);
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-coins');
    expect(tester.widget<SpCoinsPage>(find.byType(SpCoinsPage)).coins, isEmpty);
    expect(find.text('No coins yet'), findsOneWidget);
  });

  testWidgets('Silent Payments identifier copies without external actions', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final copied = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final entry = entryOf('tools-sp-transaction');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    final link = find.byWidgetPredicate(
      (widget) => widget is BullValueLink && widget.value == spDemoTxId,
    );
    await tester.tap(link);
    await tester.pumpAndSettle();
    final sheet = find.byType(BullValueSheet);
    Finder action(String label) => find.descendant(
      of: sheet,
      matching: find.textContaining(RegExp('^$label\$', caseSensitive: false)),
    );
    await tester.tap(action('Share'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    await tester.tap(link);
    await tester.pumpAndSettle();
    await tester.tap(action('View in explorer'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    expect(sheet, findsNothing);
    expect(copied, isEmpty);
    await tester.tap(link);
    await tester.pumpAndSettle();
    await tester.tap(action('Copy'));
    await tester.pumpAndSettle();
    expect(copied, [
      {'text': spDemoTxId},
    ]);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  const importHomeLinks = {
    'Recovery phrase': 'import-mnemonic',
    'Hardware wallet': 'import-hardware',
    'Watch-only': 'import-watch-only',
  };

  for (final MapEntry(key: label, value: id) in importHomeLinks.entries) {
    testWidgets('import home links $label to $id', (tester) async {
      await pumpFrame(tester, frameOf('import-home')(entryOf('import-home')));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(id).path);
      expect(tester.takeException(), isNull);
    });
  }

  const importHardwareLinks = {
    'Coldcard Q': 'import-coldcard-q',
    'Coldcard Mk4': 'import-coldcard-mk4',
    'SeedSigner': 'import-seedsigner',
    'Specter': 'import-specter',
    'Krux': 'import-krux',
    'Blockstream Jade': 'import-jade',
    'Foundation Passport': 'import-passport',
    'Keystone': 'import-keystone',
    'Ledger': 'signers-ledger-import',
    'BitBox Nova': 'signers-bitbox-import',
  };

  for (final MapEntry(key: label, value: id) in importHardwareLinks.entries) {
    testWidgets('hardware list links $label to $id', (tester) async {
      await pumpFrame(
        tester,
        frameOf('import-hardware')(entryOf('import-hardware')),
      );
      final option = find.text(label);
      await tester.scrollUntilVisible(option, 150);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(id).path);
      if (!atlasPageFrames.containsKey(id)) {
        expect(find.text('Not framed by the atlas'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('mnemonic links to script type, back, and the wallet home', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('import-home')(entryOf('import-home')));
    await tester.tap(find.text('Recovery phrase'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-mnemonic-home');

    await tester.tap(find.text('IMPORT'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/select-script-type');
    expect(find.text('Segwit'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-mnemonic-home');

    await tester.tap(find.text('IMPORT'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CONTINUE'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('home-wallet').path);
    expect(find.byType(WalletHomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('watch-only opens the scanner and closes back to import', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('import-home')(entryOf('import-home')));
    await tester.tap(find.text('Watch-only'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Scan'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_location(tester), '/import-watch-only-scanner');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-watch-only');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Jade opens the scanner and retains its firmware warning', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('import-jade')(entryOf('import-jade')));
    expect(
      find.text('Make sure your Jade is updated to the latest firmware'),
      findsOneWidget,
    );
    await tester.tap(find.text('OPEN THE CAMERA'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_location(tester), '/import-watch-only-scanner');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-jade');
    expect(tester.takeException(), isNull);
  });

  for (final (id, device) in [
    ('import-coldcard-q', 'Coldcard Q'),
    ('import-coldcard-mk4', 'Coldcard Mk4'),
  ]) {
    testWidgets('$device previews its own import NFC sheet', (tester) async {
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      await tester.tap(find.text('SCAN NFC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(NfcSessionSheet), findsOneWidget);
      expect(
        find.text('Tap your $device to import wallet descriptor via NFC'),
        findsOneWidget,
      );
      final context = tester.element(find.byType(NfcSessionSheet));
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(id).path);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('wallet Send matches app availability and opens Recipient', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final entry = entryOf('home-wallet');
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: const {'send-payment': 'confirm'},
        onSelected: (_, _) {},
        child: frameOf(entry.id)(entry),
      ),
    );
    final send = find.bySemanticsLabel(RegExp(r'^Send$'));

    Future<void> expectSend({required bool enabled, String? walletId}) async {
      expect(send, findsOneWidget);
      expect(
        tester.getSemantics(send),
        matchesSemantics(
          label: 'Send',
          isButton: true,
          hasEnabledState: true,
          isEnabled: enabled,
          hasTapAction: enabled,
          isFocusable: enabled,
          hasFocusAction: enabled,
          textDirection: TextDirection.ltr,
        ),
      );
      if (enabled) {
        final location = _location(tester);
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(_location(tester), '/send');
        final page = find.byType(
          walletId == demoLiquidWalletId ? SendAddressPage : SendPaymentPage,
        );
        expect(page, findsOneWidget);
        if (walletId != demoLiquidWalletId) {
          expect(tester.widget<SendPaymentPage>(page).recipientReady, isFalse);
        }
        final args = GoRouterState.of(tester.element(page)).extra;
        expect(
          args,
          isA<SendRouteArgs<DemoWallet>>().having(
            (args) => args.wallet?.id,
            'wallet',
            walletId,
          ),
        );
        expect(find.byType(PaymentReviewPage), findsNothing);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(_location(tester), location);
      }
    }

    // The app's home action has no selected account. Its detail action is
    // enabled only when the selected wallet has a signer.
    await expectSend(enabled: true);
    for (final (title, id, enabled) in [
      ('Secure Bitcoin', demoBitcoinWalletId, true),
      ('Instant payments', demoLiquidWalletId, true),
      ('Cold storage', demoColdWalletId, false),
    ]) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(_location(tester), '/wallet/$id');
      await expectSend(enabled: enabled, walletId: id);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/wallet');
    }
    await expectSend(enabled: true);
    semantics.dispose();
  });

  testWidgets('wallet home follows linked routes and returns on back', (
    tester,
  ) async {
    final entry = entryOf('home-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');

    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/bitcoin');
    if (!atlasPageFrames.containsKey('receive-bitcoin')) {
      expect(find.text('Not framed by the atlas'), findsOneWidget);
    }
    final router = GoRouter.of(tester.element(find.byType(Scaffold).last));
    router.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Secure Bitcoin'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet/atlas-btc');
    expect(find.byType(WalletDetailPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings');
    expect(find.byType(SettingsHubPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Home Receive keeps all mainnet methods without a selected wallet',
    (tester) async {
      final entry = entryOf('home-wallet');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      Set<ReceiveNetworkMethod> methods() => tester
          .widget<ReceiveNetworkPage>(find.byType(ReceiveNetworkPage))
          .methods;

      await tester.tap(find.text('RECEIVE'));
      await tester.pumpAndSettle();
      const allMethods = {
        ReceiveNetworkMethod.bitcoin,
        ReceiveNetworkMethod.lightning,
        ReceiveNetworkMethod.liquid,
      };
      expect(_location(tester), '/receive/bitcoin');
      expect(methods(), allMethods);
      await tester.tap(find.text('LIGHTNING'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/receive/lightning');
      expect(methods(), allMethods);
      await tester.enterText(find.byType(EditableText), '25000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('CREATE INVOICE'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/receive/lightning/qr');
      expect(methods(), allMethods);
      await tester.tap(find.text('LIQUID'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/receive/liquid');
      expect(methods(), allMethods);
    },
  );

  testWidgets('wallet home uses the app action order, balances and geometry', (
    tester,
  ) async {
    final entry = entryOf('home-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    expect(find.byType(WalletHomeScaffold), findsOneWidget);
    expect(find.byType(WalletShortcutsCard), findsOneWidget);
    expect(
      tester
          .widgetList<BullShortcut>(find.byType(BullShortcut))
          .map((action) => action.label),
      ['Activity', 'Swap', 'Exchange', 'More'],
    );
    final bar = find.byType(BullShortcutBar);
    final rect = tester.getRect(bar);
    expect(rect.left, 13);
    expect(rect.right, 377);
    final widths = tester
        .widgetList<BullShortcut>(find.byType(BullShortcut))
        .map((action) => tester.getSize(find.byWidget(action)).width);
    expect(widths.toSet(), hasLength(1));

    expect(find.text('1,665,000'), findsOneWidget);
    expect(find.text('SATS'), findsOneWidget);
    expect(find.text('1,531.80 USD', findRichText: true), findsOneWidget);
    final rows = find.byType(WalletCard);
    expect(
      tester
          .widgetList<WalletCard>(rows)
          .map((card) => (card.title, card.description, card.balanceSat)),
      [
        ('Secure Bitcoin', 'Bitcoin network', 1248000),
        ('Instant payments', 'Liquid and Lightning', 375000),
        ('Cold storage', 'Watch-Only', 42000),
      ],
    );
    expect(tester.getTopLeft(rows.first).dy, greaterThan(rect.bottom));
    expect(
      tester.getBottomLeft(find.byType(WalletPaymentActions)).dy,
      844 - 16,
    );

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    final more = find.byType(WalletShortcutsMoreSheet);
    expect(more, findsOneWidget);
    final choices = find.descendant(
      of: more,
      matching: find.byType(BullListRow),
    );
    expect(tester.widgetList<BullListRow>(choices).map((row) => row.title), [
      'Pay',
      'Hide amounts',
      'Map',
    ]);
    await tester.tap(find.text('Hide amounts'));
    await tester.pumpAndSettle();
    expect(more, findsNothing);
    expect(find.text('1,665,000'), findsNothing);
    expect(find.text('**'), findsNWidgets(4));
    expect(find.text('** USD', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected wallet links to payments, addresses and home', (
    tester,
  ) async {
    final entry = entryOf('accounts-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    expect(entry.path, '/wallet/:walletId');
    expect(_location(tester), '/wallet/atlas-btc');
    expect(find.text('SECURE BITCOIN'), findsOneWidget);
    final balanceCard = find.byType(WalletDetailBalanceCard);
    final coinsCard = find.byType(CoinsEntryCard);
    final historyRow = find.byType(TransactionHistoryRow).first;
    expect(tester.getSize(balanceCard).height, lessThan(185));
    expect(find.text('1,148.16 USD'), findsOneWidget);
    expect(tester.getTopLeft(coinsCard).dx, 0);
    expect(
      tester.getTopLeft(coinsCard).dy,
      tester.getBottomLeft(balanceCard).dy +
          BullFadingLinearProgress.defaultHeight,
    );
    expect(
      tester.getTopLeft(historyRow).dy,
      greaterThan(tester.getBottomLeft(coinsCard).dy),
    );
    expect(find.byTooltip('Hide amounts'), findsNothing);

    await tester.tap(find.byTooltip('Wallet Settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-btc');
    expect(find.byType(WalletDetailsPage), findsOneWidget);
    expect(find.byTooltip('Delete Wallet'), findsNothing);
    await tester.tap(find.text('ADDRESSES'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-btc/addresses');
    expect(find.byType(AddressesPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-btc');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet/atlas-btc');

    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/bitcoin');
    expect(find.byType(ReceiveQrPage), findsOneWidget);
    expect(
      tester
          .widget<ReceiveNetworkPage>(find.byType(ReceiveNetworkPage))
          .methods,
      {ReceiveNetworkMethod.bitcoin, ReceiveNetworkMethod.lightning},
    );
    GoRouter.of(tester.element(find.byType(ReceiveQrPage))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
    expect(find.byType(WalletHomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home passes the Liquid and watch-only wallet IDs', (
    tester,
  ) async {
    final entry = entryOf('home-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    // Enable the router's Payjoin preference before trying the watch-only wallet.
    await tester.tap(find.text('RECEIVE'));
    await tester.pumpAndSettle();
    // The settings unfold inline under "More options" (prototype
    // `r-btc-more`).
    await tester.tap(find.text('MORE OPTIONS'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BullSwitch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final enabled = tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage));
    expect(Uri.parse(enabled.qrPayload).queryParameters['pj'], isNotNull);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    for (final (title, id, watchOnly) in [
      ('Instant payments', 'atlas-lbtc', false),
      ('Cold storage', 'atlas-cold', true),
    ]) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(_location(tester), '/wallet/$id');
      final detail = tester.widget<WalletDetailPage>(
        find.byType(WalletDetailPage),
      );
      expect(detail.wallet.name, title);
      if (!watchOnly) {
        expect(find.byType(CoinsEntryCard), findsNothing);
        final detailContext = tester.element(find.byType(WalletDetailPage));
        expect(detail.coinsEntry(detailContext), isA<WalletEmptySlot>());
        expect(detail.consolidation(detailContext), isA<WalletEmptySlot>());
        final disclosure = find.byType(WalletLiquidDisclosure);
        expect(disclosure, findsOneWidget);
        await tester.tap(find.textContaining('Why?', findRichText: true));
        await tester.pumpAndSettle();
        expect(
          find.text('Instant Payments Wallet Liquid Bitcoin Risk Disclosure'),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('RECEIVE'));
      await tester.pumpAndSettle();
      if (watchOnly) {
        expect(_location(tester), '/receive/bitcoin');
        final network = tester.widget<ReceiveNetworkPage>(
          find.byType(ReceiveNetworkPage),
        );
        expect(network.methods, {ReceiveNetworkMethod.bitcoin});
        final qr = tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage));
        expect(
          qr.addressText,
          demoAddresses(
            demoColdWalletId,
            receive: true,
          ).firstWhere((address) => !address.used).value,
        );
        expect(Uri.parse(qr.qrPayload).queryParameters, isNot(contains('pj')));
        await tester.tap(find.text('MORE OPTIONS'));
        await tester.pumpAndSettle();
        expect(find.text('Payjoin'), findsNothing);
      } else {
        expect(_location(tester), '/receive/lightning');
        expect(
          tester
              .widget<ReceiveNetworkPage>(find.byType(ReceiveNetworkPage))
              .methods,
          {ReceiveNetworkMethod.lightning, ReceiveNetworkMethod.liquid},
        );
        await tester.enterText(find.byType(EditableText), '25000');
        await tester.pumpAndSettle();
        await tester.tap(find.text('CREATE INVOICE'));
        await tester.pumpAndSettle();
        expect(_location(tester), '/receive/lightning/qr');
        expect(
          tester
              .widget<ReceiveNetworkPage>(find.byType(ReceiveNetworkPage))
              .methods,
          {ReceiveNetworkMethod.lightning, ReceiveNetworkMethod.liquid},
        );
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('LIQUID'));
        await tester.pumpAndSettle();
        expect(_location(tester), '/receive/liquid');
        expect(
          tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage)).addressText,
          demoAddresses(
            demoLiquidWalletId,
            receive: true,
          ).firstWhere((address) => !address.used).value,
        );
      }
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/wallet/$id');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('wallet amount preferences are shared with detail and Coins', (
    tester,
  ) async {
    final entry = entryOf('home-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    tester
        .widget<WalletFiatBalance>(find.byType(WalletFiatBalance))
        .onCurrencyChanged('CAD');
    final scope = BullAmountScope.maybeOf(
      tester.element(find.byType(WalletHomePage)),
    );
    if (scope == null) fail('Expected the router-wide amount scope');
    final writeUnit = scope.changeDefaultUnit(.sats);
    await tester.pumpAndSettle();
    await writeUnit;
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide amounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Secure Bitcoin'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Show amounts'), findsNothing);
    expect(find.text('** CAD'), findsOneWidget);
    await tester.tap(find.text('Manage coins'));
    await tester.pumpAndSettle();
    expect(find.text('••••'), findsWidgets);
    expect(find.text('••••••'), findsNWidgets(3));
    expect(find.text('0.01248000 BTC'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show amounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Secure Bitcoin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage coins'));
    await tester.pumpAndSettle();
    expect(find.text('0.01248000 BTC'), findsOneWidget);
    expect(find.text('1,560 CAD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wallet history opens the same Liquid record shown in Activity', (
    tester,
  ) async {
    final entry = entryOf('home-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.text('Instant payments'));
    await tester.pumpAndSettle();
    final walletRow = tester
        .widget<TransactionHistoryRow>(find.byType(TransactionHistoryRow))
        .data;
    expect(walletRow.direction, TransactionHistoryDirection.incoming);
    expect(walletRow.networkLabel, 'Liquid');
    expect(walletRow.signedSats, 375000);
    expect(walletRow.status.label, '6 hours ago');
    await tester.tap(find.byType(TransactionHistoryRow));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transaction/sample-liquid');
    expect(find.text('+375,000'), findsOneWidget);
    expect(
      tester
          .widget<TransactionDetailsStatusSwitcher>(
            find.byType(TransactionDetailsStatusSwitcher),
          )
          .statusData
          ?.network
          .name,
      'liquid',
    );
    expect(find.text('Instant payments'), findsOneWidget);
    final details = find.byType(TransactionDetailsViewPage);
    final session = AtlasWalletScope.of(tester.element(details));
    final tx = session.transactions.singleWhere(
      (tx) => tx.id == 'sample-liquid',
    );
    final identifiers = tester
        .widget<TransactionDetailsViewPage>(details)
        .rows
        .whereType<TransactionDetailsIdentifierRow>();
    expect(
      identifiers
          .singleWhere(
            (row) =>
                row.label.resolve(tester.element(details)) == 'Transaction ID',
          )
          .value,
      tx.txId,
    );
    expect(
      identifiers
          .singleWhere(
            (row) => row.label.resolve(tester.element(details)) == 'Address',
          )
          .value,
      tx.address,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    final activityRow = tester.widget<TransactionHistoryEntryRow>(
      find.byWidgetPredicate(
        (widget) =>
            widget is TransactionHistoryEntryRow &&
            widget.rowKey == walletRow.key,
      ),
    );
    expect(activityRow.direction, walletRow.direction);
    expect(activityRow.network, TransactionHistoryNetwork.liquid);
    expect(activityRow.signedSats, walletRow.signedSats);
    expect(
      activityRow.status
          .resolve(tester.element(find.byType(TransactionHistoryPage)))
          .label,
      walletRow.status.label,
    );
    expect(find.textContaining('Liquid · '), findsOneWidget);
  });

  testWidgets('broadcast opens the NFC sheet separately from scanner routes', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(_location(tester), entry.path);
    expect(find.text('PSBT OR TRANSACTION HEX'), findsOneWidget);

    await tester.tap(find.text('CAMERA'));
    await pumpScannerTransition(tester);
    expect(_location(tester), entryOf('send-broadcast-scan-qr').path);
    expect(find.byType(BroadcastScanQrPage), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await pumpScannerTransition(tester);
    expect(_location(tester), entry.path);

    await tester.tap(find.text('NFC'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final sheet = find.byType(NfcSessionSheet);
    expect(sheet, findsOneWidget);
    expect(find.byType(BroadcastScanNfcPage), findsNothing);
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);

    await tester.tap(find.text('PUSHTX'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(_location(tester), entryOf('send-broadcast-scan-nfc').path);
    final scanner = find.byType(BroadcastScanNfcPage);
    expect(scanner, findsOneWidget);
    await tester.tap(
      find.descendant(of: scanner, matching: find.byTooltip('Back')),
    );
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-payment').path);
    expect(find.byType(SendPaymentPage), findsOneWidget);
  });

  testWidgets('NFC opens at its own path and goes back to broadcast', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast-scan-nfc');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(_location(tester), entry.path);
    expect(find.byType(NfcSessionPolling), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-broadcast').path);
    await tester.tap(find.text('PUSHTX'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(_location(tester), entry.path);
  });

  testWidgets(
    'broadcast reviews fixed data without a paste or broadcast action',
    (tester) async {
      final entry = entryOf('send-broadcast');
      await pumpVariant(tester, entry.id, 'review');
      final review = find.byType(BroadcastTransactionReview);
      expect(review, findsOneWidget);
      final page = tester.widget<BroadcastSignedTxPage>(
        find.byType(BroadcastSignedTxPage),
      );
      page.onPaste('offline fixture');
      await tester.pump();
      expect(find.byType(BroadcastTransactionReview), findsOneWidget);
      expect(page.onBroadcast, isNull);
      final items = tester.widgetList<BullDetailsTableItem>(
        find.descendant(
          of: review,
          matching: find.byType(BullDetailsTableItem),
        ),
      );
      expect(items.map((item) => item.label), [
        'Transaction ID',
        'Input 1',
        'To 1',
        'Change',
        'Fee rate',
        'Fees',
        'Total to send',
      ]);
      expect(items.every((item) => item.mutedLabel), isTrue);
      await tester.tap(
        find.descendant(
          of: find.byWidgetPredicate(
            (widget) =>
                widget is BullDetailsTableItem && widget.label == 'Input 1',
          ),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is BullValueLink && widget.value == sendDemoInputAddress,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final identifierSheet = find.byType(BullValueSheet);
      expect(identifierSheet, findsOneWidget);
      expect(find.text('View in explorer'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      Navigator.of(tester.element(identifierSheet)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show this amount in BTC'));
      await tester.pumpAndSettle();
      expect(find.text('−0.00125'), findsOneWidget);
    },
  );

  testWidgets('Broadcast success goes Home via Done', (tester) async {
    await pumpVariant(tester, 'send-broadcast', 'success');
    expect(
      tester
          .widget<BroadcastSignedTxPage>(find.byType(BroadcastSignedTxPage))
          .sent,
      isTrue,
    );
    expect(find.text('SENT'), findsOneWidget);
    expect(find.byType(BroadcastTransactionReview), findsNothing);
    final done = find.widgetWithText(BullButton, 'DONE');
    await tester.ensureVisible(done);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('home-wallet').path);
    expect(find.byType(WalletHomePage), findsOneWidget);
  });

  testWidgets('Consolidation success returns to the originating Send amount', (
    tester,
  ) async {
    final entry = entryOf('send-payment');
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: const {
          'send-payment': 'amount-consolidation',
          'send-consolidation': 'success',
        },
        onSelected: (_, _) {},
        child: frameOf(entry.id)(entry),
      ),
    );
    expect(find.bySemanticsLabel('To $sendDemoLiquidAddress'), findsOneWidget);
    final consolidate = find.text('Consolidate the wallet');
    await tester.ensureVisible(consolidate);
    await tester.tap(consolidate);
    await tester.pumpAndSettle();
    expect(_location(tester), '/consolidate/$demoLiquidWalletId');
    expect(find.text('Consolidation started'), findsOneWidget);
    await tester.tap(find.widgetWithText(BullButton, 'DONE'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    expect(consolidate, findsOneWidget);
  });

  testWidgets('broadcast variants change without leaving the route', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast');
    final frame = frameOf(entry.id)(entry);
    final variant = ValueNotifier('input');
    addTearDown(variant.dispose);
    await pumpFrame(
      tester,
      ValueListenableBuilder<String>(
        valueListenable: variant,
        child: frame,
        builder: (context, value, child) => AtlasFixtureSelection(
          values: {entry.id: value},
          onSelected: (_, _) {},
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
    final page = find.byType(BroadcastSignedTxPage);
    final review = find.byType(BroadcastTransactionReview);
    final input = find.text('PSBT OR TRANSACTION HEX');
    Future<void> choose(String value) async {
      variant.value = value;
      await tester.pumpAndSettle();
      expect(_location(tester), entry.path);
    }

    await choose('invalid');
    expect(
      tester.widget<BroadcastSignedTxPage>(page).error,
      BroadcastSignedTxIssue.invalidTransaction,
    );
    await choose('review');
    expect(tester.widget<BroadcastSignedTxPage>(page).error, isNull);
    expect(review, findsOneWidget);

    await choose('input');
    expect(input, findsOneWidget);
    // The payment scene keeps moving: it never settles.
    variant.value = 'success';
    await tester.pump();
    expect(tester.widget<BroadcastSignedTxPage>(page).sent, isTrue);
    await choose('input');
    expect(review, findsNothing);
    expect(input, findsOneWidget);
  });

  testWidgets('QR shares the viewfinder without native camera controls', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast-scan-qr');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final surface = tester.widget<QrScannerSurface>(
      find.byType(QrScannerSurface),
    );
    expect(surface.preview, isA<ColoredBox>());
    final viewfinder = tester.widget<BullQrViewfinder>(
      find.byType(BullQrViewfinder),
    );
    final searchTime = viewfinder.controller.searchTime;
    await tester.pump(const Duration(milliseconds: 400));
    expect(viewfinder.controller.searchTime, greaterThan(searchTime));
    for (final icon in [
      Icons.flash_off,
      Icons.photo_library,
      Icons.switch_camera,
    ]) {
      expect(find.widgetWithIcon(IconButton, icon), findsNothing);
    }
  });

  testWidgets('QR opens at its own path and closes to broadcast', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast-scan-qr');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(_location(tester), entry.path);
    expect(find.text('2 / 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await pumpScannerTransition(tester);
    expect(_location(tester), entryOf('send-broadcast').path);
    await tester.tap(find.text('CAMERA'));
    await pumpScannerTransition(tester);
    expect(_location(tester), entry.path);
  });

  testWidgets('generated scanner links return through the original stack', (
    tester,
  ) async {
    final settings = entryOf('settings-wallet');
    await pumpFrame(tester, frameOf(settings.id)(settings));
    await tester.tap(find.text('Broadcast a transaction'));
    await tester.pumpAndSettle();
    final broadcast = entryOf('send-broadcast');
    expect(_location(tester), broadcast.path);

    await tester.tap(find.text('CAMERA'));
    await pumpScannerTransition(tester);
    expect(_location(tester), entryOf('send-broadcast-scan-qr').path);
    await tester.tap(find.byTooltip('Close'));
    await pumpScannerTransition(tester);
    expect(_location(tester), broadcast.path);

    await tester.tap(find.text('PUSHTX'));
    await pumpScannerTransition(tester);
    expect(_location(tester), entryOf('send-broadcast-scan-nfc').path);
    await tester.tap(find.byTooltip('Back'));
    await pumpScannerTransition(tester);
    expect(_location(tester), broadcast.path);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), settings.path);
  });

  testWidgets('unframed recipient scanner reports an unavailable action', (
    tester,
  ) async {
    final entry = entryOf('send-payment');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.bySemanticsLabel('Scan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Not available in this preview'), findsOneWidget);
    expect(_location(tester), entry.path);
    expect(find.byType(BroadcastScanQrPage), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'direct consolidation neither submits nor pops without a caller',
    (tester) async {
      final entry = entryOf('send-consolidation');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      expect(entry.path, '/consolidate/:walletId');
      expect(_location(tester), '/consolidate/demo-liquid');
      expect(find.text('612,000 SATS', findRichText: true), findsOneWidget);
      expect(find.text('300'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      expect(_money('960 sats'), findsOneWidget);
      final submit = find.widgetWithText(BullButton, 'CONSOLIDATE');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Consolidation started'), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/consolidate/demo-liquid');
      expect(find.byType(ConsolidationPage), findsOneWidget);
    },
  );

  for (final (variant, text) in [
    ('unknown-fee', '—'),
    ('broadcasting', 'Consolidating…'),
    ('failure', 'Consolidation failed'),
  ]) {
    testWidgets('consolidation preview shows $variant', (tester) async {
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {'send-consolidation': variant},
          onSelected: (_, _) {},
          child: frameOf('send-consolidation')(entryOf('send-consolidation')),
        ),
      );
      expect(find.text(text), findsOneWidget);
      expect(find.text('300'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
      final action = tester.widget<BullButton>(find.byType(BullButton));
      expect(action.loading, variant == 'broadcasting');
      expect(action.disabled, variant == 'broadcasting');
    });
  }

  testWidgets('fee replacement previews fixed custom and fastest states', (
    tester,
  ) async {
    final entry = entryOf('send-replace-by-fee');
    final page = find.byType(ReplaceByFeePage);
    final field = find.byType(TextField);
    final broadcast = find.widgetWithText(BullButton, 'BROADCAST');
    for (final (variant, rate) in [
      ('custom', '5'),
      ('fastest', null),
      ('below-floor', '2.5'),
    ]) {
      await pumpVariant(tester, entry.id, variant);
      expect(_location(tester), entry.path);
      if (rate == null) {
        expect(field, findsNothing);
        expect(find.text('Fee Rate: 8.5 sat/vbyte'), findsOneWidget);
      } else {
        expect(tester.widget<TextField>(field).controller?.text, rate);
        expect(tester.widget<TextField>(field).readOnly, isFalse);
      }
      expect(
        tester.widget<ReplaceByFeePage>(page).options?.fastestSelected,
        variant == 'fastest',
      );
      expect(
        tester.widget<BullButton>(broadcast).disabled,
        variant == 'below-floor',
      );
    }
    expect(find.text('Minimum 3.02 sat/vB.'), findsOneWidget);
  });

  testWidgets('fee replacement returns to its activity caller', (tester) async {
    final entry = entryOf('send-replace-by-fee');
    final history = entryOf('activity-list');
    await pumpFrame(tester, frameOf(history.id)(history));
    await tester.tap(find.byKey(const ValueKey('sample-pending')));
    await tester.pumpAndSettle();
    final callerPath = _location(tester);
    expect(callerPath, '/transaction/sample-pending');
    await tester.tap(find.text('SPEED UP'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), callerPath);
  });

  testWidgets('send-payment defaults to Recipient at its manifest path', (
    tester,
  ) async {
    final entry = entryOf('send-payment');
    await pumpFrame(tester, frameOf(entry.id)(entry));

    final page = find.byType(SendPaymentPage);
    expect(tester.widget<SendPaymentPage>(page).recipientReady, isFalse);
    expect(find.byType(PaymentReviewPage), findsNothing);
    final router = GoRouter.of(tester.element(page));
    expect(router.routerDelegate.currentConfiguration.uri.path, entry.path);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Send Amount is editable and Continue selects a fixed fixture', (
    tester,
  ) async {
    final entry = entryOf('send-payment');
    (String, String)? selected;
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: {entry.id: 'amount'},
        onSelected: (id, value) => selected = (id, value),
        child: frameOf(entry.id)(entry),
      ),
    );
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).readOnly, isFalse);
    await tester.enterText(field, '340000');
    await tester.pump();
    final amount = tester.widget<BullAmountInput>(find.byType(BullAmountInput));
    expect(amount.amountController.text, '340000');
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == 'Next',
      ),
    );
    expect(selected, ('send-payment', 'confirm'));
    expect(_location(tester), entry.path);
  });

  for (final (variant, reviewVariant, wallet, address, sats, fee, invoice) in [
    (
      'amount',
      'confirm',
      demoBitcoinWalletId,
      sendDemoBitcoinAddress,
      250000,
      1240,
      false,
    ),
    (
      'amount-liquid',
      'confirm-liquid',
      demoLiquidWalletId,
      sendDemoLiquidAddress,
      250000,
      250,
      false,
    ),
    (
      'invoice-amount',
      'confirm-invoice',
      demoBitcoinWalletId,
      sendDemoInvoice,
      1000,
      240,
      true,
    ),
  ]) {
    testWidgets(
      'Send $variant continues to its review and returns step by step',
      (tester) async {
        final entry = entryOf('send-payment');
        var selection = variant;
        await pumpFrame(
          tester,
          StatefulBuilder(
            builder: (_, setState) => AtlasFixtureSelection(
              values: {entry.id: selection},
              onSelected: (_, value) => setState(() => selection = value),
              child: frameOf(entry.id)(entry),
            ),
          ),
        );
        final dropdown = find.byType(BullDropdown<String>);
        BullDropdown<String> picker() =>
            tester.widget<BullDropdown<String>>(dropdown);
        expect(picker().items.map((item) => item.value), [
          demoBitcoinWalletId,
          demoLiquidWalletId,
        ]);
        expect(picker().value, wallet);
        expect(picker().onChanged, isNull);
        final page = tester.widget<SendPaymentPage>(
          find.byType(SendPaymentPage),
        );
        expect(find.bySemanticsLabel('To $address'), findsOneWidget);
        expect(find.byType(BullCopyField), findsNothing);
        expect(find.text('TO'), findsNothing);
        final amountField = find.byType(BullAmountInput);
        final amount = tester.widget<BullAmountInput>(amountField);
        expect(amount.hero, isTrue);
        expect(amount.framed, isFalse);
        expect(
          find.descendant(of: amountField, matching: find.text('MAX')),
          findsNothing,
        );
        if (!invoice) expect(find.text('MAX'), findsOneWidget);
        expect(amount.amountController.text, '$sats');
        expect(amount.readOnly, invoice);
        expect(page.showSettings, variant == 'amount');
        expect(page.onMax != null, !invoice);
        page.onSettings();
        page.onMax?.call();
        await tester.pumpAndSettle();
        expect(selection, variant);

        await tester.tap(
          find.byWidgetPredicate(
            (widget) => widget is BullButton && widget.label == 'Next',
          ),
        );
        await tester.pumpAndSettle();
        expect(selection, reviewVariant);
        expect(find.byType(PaymentReviewPage), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) => widget is BullValueLink && widget.value == address,
          ),
          findsOneWidget,
        );
        expect(
          _money('−${fee == 1240 ? '1,240' : '$fee'} sats'),
          findsOneWidget,
        );
        expect(_location(tester), entry.path);

        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(selection, variant);
        expect(find.byType(SendPaymentPage), findsOneWidget);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
        expect(selection, switch (variant) {
          'amount-liquid' => 'address-recognized-liquid',
          'invoice-amount' => 'address-recognized-invoice',
          _ => 'address-recognized',
        });
        final recipient = tester.widget<SendAddressInput>(
          find.byType(SendAddressInput),
        );
        expect(recipient.value, address);
        expect(recipient.recognised, isTrue);
        if (invoice) {
          expect(recipient.kind, SendDestinationKind.lightningInvoice);
          expect(recipient.amountSat, sendDemoInvoiceSats);
          expect(find.text('1,000 SATS VIA LIGHTNING TO'), findsOneWidget);
          expect(find.text('Lightning invoice · 1,000 sats'), findsNothing);
        }
        await tester.tap(
          find.byWidgetPredicate(
            (widget) => widget is BullButton && widget.label == 'Continue',
          ),
        );
        await tester.pumpAndSettle();
        expect(selection, variant);
        expect(_location(tester), entry.path);
      },
    );
  }

  testWidgets('Send invoice confirmation shows its Bitcoin swap fees', (
    tester,
  ) async {
    await pumpVariant(tester, 'send-payment', 'confirm-invoice');
    expect(find.text('Fast'), findsNothing);
    expect(find.text('Swap ID'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is BullValueLink && widget.value == 'atlas-invoice-swap',
      ),
      findsOneWidget,
    );
    final fee = _money('−240 sats');
    await tester.ensureVisible(fee);
    await tester.tap(fee);
    await tester.pumpAndSettle();
    for (final (label, value) in [
      ('Send network fee', '−100 sats'),
      ('Swap fee (0.1%)', '−140 sats'),
    ]) {
      expect(find.text(label), findsOneWidget);
      expect(_money(value), findsOneWidget);
    }
    expect(find.text('Receive network fee'), findsNothing);
    expect(find.text('Server network fees'), findsNothing);
  });

  testWidgets('Send Bitcoin invoice warns about high fees and a slow payment', (
    tester,
  ) async {
    await pumpVariant(tester, 'send-payment', 'confirm-invoice');
    expect(find.text('High fee warning'), findsOneWidget);
    expect(
      find.text('Total fee is 24.00% of the amount you are sending'),
      findsOneWidget,
    );
    expect(find.text('Slow Payment Warning'), findsOneWidget);
    expect(
      find.text('Bitcoin swaps will take time to confirm.'),
      findsOneWidget,
    );
  });

  testWidgets('Send Liquid Recipient does not show Advanced settings', (
    tester,
  ) async {
    final entry = entryOf('home-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.text('Instant payments'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Send$')));
    await tester.pumpAndSettle();
    final page = find.byType(SendAddressPage);
    final input = tester.widget<SendAddressInput>(
      find.byType(SendAddressInput),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isFalse);
    expect(input.value, isEmpty);
    expect(tester.widget<SendAddressPage>(page).onSettings, isNull);
  });

  testWidgets('Send recipient states are selected as fixtures', (tester) async {
    for (final (variant, recognized, hasError) in [
      ('address', false, false),
      ('address-recognized', true, false),
      ('address-invalid', false, true),
    ]) {
      await pumpVariant(tester, 'send-payment', variant);
      final input = tester.widget<SendAddressInput>(
        find.byType(SendAddressInput),
      );
      expect(input.recognised, recognized);
      expect(input.error != null, hasError);
      expect(
        find.descendant(
          of: find.byType(SendAddressInput),
          matching: find.text(
            recognized ? 'VIA BITCOIN TO' : "TO RECIPIENT'S ADDRESS",
          ),
        ),
        findsOneWidget,
      );
      if (!recognized) {
        expect(find.text('Paste a payment address or invoice'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).readOnly,
          isFalse,
        );
      }
      final page = tester.widget<SendPaymentPage>(find.byType(SendPaymentPage));
      expect(page.onContinue != null, recognized);
    }
  });

  testWidgets('Send opens its whole address to copy or clear it', (
    tester,
  ) async {
    final copied = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    const id = 'send-payment';
    var variant = 'address-recognized';
    await pumpFrame(
      tester,
      StatefulBuilder(
        builder: (_, setState) => AtlasFixtureSelection(
          values: {id: variant},
          onSelected: (_, next) => setState(() => variant = next),
          child: frameOf(id)(entryOf(id)),
        ),
      ),
    );
    final link = find.byWidgetPredicate(
      (widget) =>
          widget is BullValueLink && widget.value == sendDemoBitcoinAddress,
    );
    await tester.tap(link);
    await tester.pumpAndSettle();
    final sheet = find.byType(BullSheetContent);
    expect(sheet, findsOneWidget);
    expect(
      find.widgetWithText(SelectableText, sendDemoBitcoinAddress),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Clear')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Edit')),
      findsNothing,
    );
    await tester.tap(find.text('View in explorer'));
    await tester.pumpAndSettle();
    expect(copied, isEmpty);
    expect(sheet, findsNothing);
    await tester.tap(link);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(copied, [
      {'text': sendDemoBitcoinAddress},
    ]);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: sheet, matching: find.text('Clear')));
    await tester.pumpAndSettle();
    expect(variant, 'address');
    expect(link, findsNothing);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
  });

  for (final (id, variant, type, sats, btc, fee, debit) in [
    (
      'send-payment',
      'confirm',
      PaymentReviewPage,
      '−250,000',
      '−0.0025',
      '−1,240 sats',
      '−251,240 sats',
    ),
    (
      'send-broadcast',
      'review',
      BroadcastTransactionReview,
      '−125,000',
      '−0.00125',
      '−482 sats',
      '−125,482 sats',
    ),
  ]) {
    testWidgets('$id review follows the wallet unit and amount privacy', (
      tester,
    ) async {
      await pumpVariant(tester, id, variant);
      final session = AtlasWalletScope.of(tester.element(find.byType(type)));
      expect(find.text(sats), findsOneWidget);
      expect(_money(fee), findsOneWidget);
      expect(_money(debit), findsOneWidget);
      await tester.tap(find.byTooltip('Show this amount in BTC'));
      await tester.pumpAndSettle();
      expect(session.unit, BitcoinUnit.btc);
      expect(find.text(btc), findsOneWidget);
      expect(_money(fee), findsOneWidget);
      session.hideAmounts = true;
      await tester.pumpAndSettle();
      expect(find.text('**'), findsOneWidget);
      expect(find.text('** sats'), findsWidgets);
      expect(_money(fee), findsNothing);
      expect(_money(debit), findsNothing);
      expect(find.text(fee), findsNothing);
      expect(find.text(debit), findsNothing);
      expect(find.textContaining('USD'), findsNothing);
      await tester.tap(find.byTooltip('Show this amount in sats'));
      await tester.pumpAndSettle();
      expect(session.unit, BitcoinUnit.sats);
      session.hideAmounts = false;
      await tester.pumpAndSettle();
      expect(find.text(sats), findsOneWidget);
    });
  }

  for (final variant in ['amount', 'invoice-amount', 'confirm']) {
    testWidgets('send-payment keeps its real $variant as an offline preview', (
      tester,
    ) async {
      final entry = entryOf('send-payment');
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {entry.id: variant},
          onSelected: (_, _) {},
          child: frameOf(entry.id)(entry),
        ),
      );
      if (variant == 'confirm') {
        final copied = <Object?>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.setData') copied.add(call.arguments);
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final page = find.byType(PaymentReviewPage);
        expect(page, findsOneWidget);
        expect(_money('−251,240 sats'), findsOneWidget);
        final recipient = find.byWidgetPredicate(
          (widget) =>
              widget is BullValueLink && widget.value == sendDemoBitcoinAddress,
        );
        await tester.ensureVisible(recipient);
        await tester.tap(recipient);
        await tester.pumpAndSettle();
        final sheet = find.byType(BullValueSheet);
        expect(
          tester.widget<BullValueSheet>(sheet).value,
          sendDemoBitcoinAddress,
        );
        Finder action(String label) => find.descendant(
          of: sheet,
          matching: find.textContaining(
            RegExp('^$label\$', caseSensitive: false),
          ),
        );
        await tester.tap(action('Share'));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        await tester.tap(recipient);
        await tester.pumpAndSettle();
        await tester.tap(action('View in explorer'));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(copied, isEmpty);
        await tester.tap(recipient);
        await tester.pumpAndSettle();
        await tester.tap(action('Copy'));
        await tester.pumpAndSettle();
        expect(copied, [
          {'text': sendDemoBitcoinAddress},
        ]);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        final confirm = find.byWidgetPredicate(
          (widget) => widget is BullButton && widget.label == 'Confirm',
        );
        expect(tester.widget<BullButton>(confirm).disabled, isTrue);
        expect(page, findsOneWidget);
      } else {
        final page = tester.widget<SendPaymentPage>(
          find.byType(SendPaymentPage),
        );
        expect(page.recipientReady, isTrue);
        expect(page.showMax, variant == 'amount');
        expect(page.onContinue, isNotNull);
      }
      expect(_location(tester), '/send');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Payjoin fallback switches between details and payment status', (
    tester,
  ) async {
    final entry = entryOf('activity-payjoin');
    final semantics = tester.ensureSemantics();
    try {
      await pumpFrame(tester, frameOf(entry.id)(entry));
      expect(find.text('Aborted'), findsOneWidget);

      await tester.tap(find.text('STATUS'));
      await tester.pump();
      expect(find.byType(TransactionPaymentStatus), findsOneWidget);
      expect(find.text('PAYMENT SENT'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(
        tester.getSize(find.byTooltip('Close')).shortestSide,
        greaterThanOrEqualTo(48),
      );

      await tester.tap(find.text('DETAILS'));
      await tester.pump();
      expect(find.text('Aborted'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('activity rows and Back navigate in the nested router', (
    tester,
  ) async {
    final entry = entryOf('activity-list');
    final build = atlasPageFrames[entry.id];
    if (build == null) fail('Activity has no page frame');
    await pumpFrame(tester, build(entry));

    final page = find.byType(TransactionHistoryPage);
    expect(page, findsOneWidget);
    final router = GoRouter.of(tester.element(page));
    expect(find.text('ACTIVITY'), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/transactions',
    );

    await tester.tap(find.byKey(const ValueKey('sample-pending')));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transaction/sample-pending');
    expect(find.byType(TransactionDetailsViewPage), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sample-pending')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sample-receive')));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transaction/sample-receive');
    expect(find.byType(TransactionDetailsViewPage), findsOneWidget);
    expect(find.text('RECEIVED'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('+125,000'), findsOneWidget);
    await tester.tap(find.byTooltip('BTC'));
    await tester.pumpAndSettle();
    expect(find.text('+0.00125'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transactions');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/wallet');
  });

  for (final (variant, any, dates) in [
    ('ready', 2, <String>[]),
    ('start', 1, ['Jan 15, 2024']),
    ('end', 1, ['Jun 30, 2024']),
    ('range', 0, ['Jan 15, 2024', 'Jun 30, 2024']),
  ]) {
    testWidgets('the Activity export sheet shows the $variant date range', (
      tester,
    ) async {
      await pumpVariant(tester, 'activity-export', variant);
      await tester.pumpAndSettle();
      expect(find.byType(ExportTransactionsSheet), findsOneWidget);
      expect(find.text('Any'), findsNWidgets(any));
      for (final date in dates) {
        expect(find.text(date), findsOneWidget);
      }
    });
  }

  testWidgets('the Activity export sheet clears a chosen range', (
    tester,
  ) async {
    const id = 'activity-export';
    await pumpFrame(
      tester,
      frameOf(id)(entryOf(id)),
      initialVariants: const {id: 'range'},
    );
    await tester.pumpAndSettle();
    expect(find.text('Jan 15, 2024'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear text').first);
    await tester.pumpAndSettle();
    expect(find.text('Jan 15, 2024'), findsNothing);
    expect(find.text('Jun 30, 2024'), findsOneWidget);
    expect(find.text('Any'), findsOneWidget);
  });

  testWidgets('the history behind the export sheet reopens its filter sheet', (
    tester,
  ) async {
    const id = 'activity-export';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(BullButton, 'EXPORT CSV'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sell').last);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final row in tester.widgetList<BullMultiSegmented>(
          find.byType(BullMultiSegmented),
        ))
          for (final id in row.selectedValues) row.labelBuilder?.call(id),
      ],
      ['Send', 'Sell'],
    );
    expect(tester.takeException(), isNull);
  });

  for (final id in ['activity-list', 'activity-export']) {
    testWidgets('$id applies combined Send and Receive history filters', (
      tester,
    ) async {
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      await tester.pumpAndSettle();
      if (id == 'activity-export') {
        await tester.tap(find.widgetWithText(BullButton, 'EXPORT CSV'));
        await tester.pumpAndSettle();
      }

      final sent = find.byKey(const ValueKey('sample-pending'));
      final received = find.byKey(const ValueKey('sample-receive'));
      expect(sent, findsOneWidget);
      expect(received, findsOneWidget);
      Future<void> toggle(String label) async {
        await tester.tap(find.byTooltip('Filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
      }

      await toggle('Send');
      expect(sent, findsOneWidget);
      expect(received, findsNothing);
      await toggle('Receive');
      expect(sent, findsOneWidget);
      expect(received, findsOneWidget);
      await toggle('Send');
      expect(sent, findsNothing);
      expect(received, findsOneWidget);
      if (id == 'activity-export') {
        await toggle('Buy');
        expect(received, findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a navigation outside the framed route says so', (tester) async {
    final entry = entryOf('send-payment');
    await pumpFrame(
      tester,
      AtlasNavigableFrame(entry: entry, builder: (_) => const _NavigatesAway()),
    );
    await tester.pumpAndSettle();

    // Every framed page is a route of the nested router, so a location outside
    // that set lands on the explicit fallback rather than GoRouter's default
    // error page.
    expect(find.text('Not framed by the atlas'), findsOneWidget);
    expect(find.text('/off-the-atlas'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'coins filters and selects a row without inventing a detail route',
    (tester) async {
      final entry = entryOf('accounts-coins');
      expect(entry.status, 'covered');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      await tester.pumpAndSettle();
      expect(_location(tester), '/coins');
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('12 confs'), findsOneWidget);

      // A tap ticks a row, as in the app; it opens no detail route.
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/coins');
      expect(find.byType(TransactionDetailsViewPage), findsNothing);
      expect(find.text('1 SELECTED'), findsOneWidget);
      await tester.tap(find.text('Savings'));
      await tester.pumpAndSettle();
      expect(find.text('1 SELECTED'), findsNothing);

      await tester.tap(find.byTooltip('Sort & Filter'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BullFilterSheet);
      expect(sheet, findsOneWidget);
      expect(find.text('Largest'), findsOneWidget);
      expect(find.text('STATUS'), findsOneWidget);
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Frozen')),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_location(tester), '/coins');
      expect(find.text('1 of 3 shown'), findsOneWidget);
      expect(find.text('Reserve'), findsOneWidget);
      expect(find.text('Savings'), findsNothing);
      await tester.tap(find.text('Clear all'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1,178,000 SATS', findRichText: true));
      await tester.pumpAndSettle();
      // Prototype `wa-coins`: Freeze, Sweep and Send under the list.
      expect(find.text('1 SELECTED'), findsOneWidget);
      expect(find.text('Sweep'), findsOneWidget);
      expect(find.text('Send'), findsOneWidget);
      await tester.tap(find.text('Freeze'));
      await tester.pumpAndSettle();
      expect(find.byType(FreezeConfirmDialog), findsOneWidget);
      expect(find.text('Freeze 1 coin?'), findsOneWidget);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(find.byType(FreezeConfirmDialog), findsNothing);
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Close'));
      } finally {
        semantics.dispose();
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/wallet');
      expect(find.byType(WalletHomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Security PIN opens from App and Back returns to App', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));

    expect(find.text('PIN'), findsNothing);
    await tester.tap(find.text('App'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PIN'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/pin-code');
    expect(find.byType(PinSettingsPage), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-app').path);
    expect(find.byType(SettingsListPage), findsOneWidget);
  });

  testWidgets('the splash links to the wallet home and the recovery options', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('start-splash')(entryOf('start-splash')));

    await tester.tap(find.text('IMPORT WALLET'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-options');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/splash');

    await tester.tap(find.text('CREATE WALLET'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('onboarding traverses recovery and pops both pages', (
    tester,
  ) async {
    final entry = entryOf('start-onboarding');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.text('IMPORT WALLET'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-options');

    await tester.tap(find.text('Encrypted vault'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-options');

    await tester.tap(find.text('Recovery phrase'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-from-physical');
    final recovery = find.byType(OnboardingPhysicalRecoveryPage);
    final copy = OnboardingLocalizations.of(tester.element(recovery));
    expect(
      find.text(copy.onboardingRecoverWallet.toUpperCase()),
      findsOneWidget,
    );
    expect(
      find.descendant(of: recovery, matching: find.byType(AtlasMnemonicEntry)),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-options');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding');
  });

  testWidgets('wallet details passes its wallet id to Addresses and returns', (
    tester,
  ) async {
    final entry = entryOf('accounts-settings-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final fields = tester
        .widget<WalletDetailsPage>(find.byType(WalletDetailsPage))
        .fields;
    final xpub = fields?.singleWhere((field) => field.label == 'Pubkey').value;
    final descriptor = fields
        ?.singleWhere((field) => field.label == 'Descriptor')
        .value;
    expect(xpub, matches(RegExp(r'^xpub[1-9A-HJ-NP-Za-km-z]{107}$')));
    expect(descriptor, "wpkh([b011b011/84'/0'/0']$xpub/0/*)");
    await tester.tap(find.text('ADDRESSES'));
    await tester.pumpAndSettle();
    expect(
      _location(tester),
      '/settings/wallet-details/atlas-savings/addresses',
    );

    Finder address(String value) => find.byWidgetPredicate(
      (widget) => widget is BullValueLink && widget.value == value,
    );
    final receiveAddress = address(
      'bc1qpqyqszqgpqyqszqgpqyqszqgpqyqszqg23t9qq',
    );
    expect(receiveAddress, findsOneWidget);
    await tester.tap(receiveAddress);
    await tester.pumpAndSettle();
    final sheet = find.byType(BullValueSheet);
    expect(sheet, findsOneWidget);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(find.text('Copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(
      address('bc1qpyysjzgfpyysjzgfpyysjzgfpyysjzgftp2y2q'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-savings');
  });

  testWidgets(
    'addresses derive their balances from the selected account UTXOs',
    (tester) async {
      final entry = entryOf('home-wallet');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      for (final (title, id) in [
        ('Secure Bitcoin', demoBitcoinWalletId),
        ('Cold storage', demoColdWalletId),
      ]) {
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Wallet Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('ADDRESSES'));
        await tester.pumpAndSettle();
        final accountCoins = demoCoins[id] ?? [];
        final firstReceive = accountCoins.firstWhere((coin) => coin.isReceive);
        final firstAddress = tester.widget<BullValueLink>(
          find.byType(BullValueLink).first,
        );
        final firstBalance = tester.widget<AddressDetailBalance>(
          find.byType(AddressDetailBalance).first,
        );
        expect(firstAddress.value, firstReceive.address);
        expect(firstBalance.balanceSat, firstReceive.sats);
        if (id == demoColdWalletId) {
          expect(
            firstAddress.value,
            isNot(demoCoins[demoBitcoinWalletId]?.first.address),
          );
          await tester.tap(find.text('Change'));
          await tester.pumpAndSettle();
          expect(find.text('No addresses found'), findsOneWidget);
        }
        for (var i = 0; i < 3; i++) {
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        }
        expect(_location(tester), '/wallet');
      }
    },
  );

  testWidgets(
    'select all replaces selection and frozen coins persist per wallet',
    (tester) async {
      final entry = entryOf('home-wallet');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      CoinsPage coins() => tester.widget<CoinsPage>(find.byType(CoinsPage));
      CoinsEntrySubtitleText subtitle() => tester
          .widget<CoinsEntrySubtitleText>(find.byType(CoinsEntrySubtitleText));
      Future<void> back() async {
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }

      Future<void> openCoins() async {
        await tester.tap(find.text('Manage coins'));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('Secure Bitcoin'));
      await tester.pumpAndSettle();
      expect(subtitle().frozenSat, BigInt.from(18000));
      await openCoins();
      coins().onSelect('sample-reserve');
      await tester.pump();
      expect(
        coins().coins.where((coin) => coin.selected).map((coin) => coin.id),
        ['sample-reserve'],
      );
      coins().onSelectAll();
      await tester.pump();
      expect(
        coins().coins.where((coin) => coin.selected).map((coin) => coin.id),
        ['sample-savings', 'sample-change'],
      );
      coins().onSend();
      await tester.pumpAndSettle();
      for (final sweep in [false, true]) {
        if (sweep) {
          coins().onSweep();
          await tester.pumpAndSettle();
        }
        expect(_location(tester), '/send');
        final address = find.byType(SendAddressPage);
        final args = GoRouterState.of(tester.element(address)).extra;
        expect(
          args,
          isA<SendRouteArgs<DemoWallet>>()
              .having((args) => args.wallet?.id, 'wallet', demoBitcoinWalletId)
              .having((args) => args.isSweep, 'sweep', sweep)
              .having(
                (args) => args.selectedOutpoints,
                'selected coins',
                demoCoins[demoBitcoinWalletId]
                    ?.where((coin) => coin.id != 'sample-reserve')
                    .map((coin) => coin.outpoint)
                    .toSet(),
              ),
        );
        expect(find.byType(PaymentReviewPage), findsNothing);
        await back();
      }
      coins().onExitSelect();
      await tester.pump();
      coins().onSelect('sample-savings');
      await tester.pump();
      coins().onFreeze();
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(FreezeConfirmDialog),
          matching: find.text('FREEZE'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await back();
      expect(subtitle().frozenSat, BigInt.from(1196000));
      await openCoins();
      expect(
        coins().coins
            .singleWhere((coin) => coin.id == 'sample-savings')
            .isFrozen,
        isTrue,
      );
      await back();
      await back();
      await tester.tap(find.text('Cold storage'));
      await tester.pumpAndSettle();
      expect(subtitle().frozenSat, BigInt.zero);
      await openCoins();
      expect(coins().coins.single.id, 'sample-cold');
      coins().onSelect('sample-cold');
      await tester.pump();
      expect(coins().selection?.canSpend, isTrue);
      for (final sweep in [false, true]) {
        (sweep ? coins().onSweep : coins().onSend)();
        await tester.pumpAndSettle();
        expect(_location(tester), '/send');
        final address = find.byType(SendAddressPage);
        expect(
          GoRouterState.of(tester.element(address)).extra,
          isA<SendRouteArgs<DemoWallet>>()
              .having((args) => args.wallet?.id, 'wallet', demoColdWalletId)
              .having((args) => args.isSweep, 'sweep', sweep)
              .having((args) => args.selectedOutpoints.length, 'outpoints', 1),
        );
        await back();
      }
      final session = AtlasWalletScope.of(
        tester.element(find.byType(CoinsPage)),
      );
      session.setFrozen(demoColdWalletId, {'sample-cold'}, frozen: true);
      await tester.pump();
      expect(coins().selection?.canSpend, isFalse);
      coins().onSend();
      coins().onSweep();
      await tester.pump();
      expect(_location(tester), '/coins');
      expect(find.byType(PaymentReviewPage), findsNothing);
      coins().onExitSelect();
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the Coins list ticks exactly the coins that are tapped', (
    tester,
  ) async {
    final entry = entryOf('accounts-coins');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    CoinsPage coins() => tester.widget<CoinsPage>(find.byType(CoinsPage));
    Set<String> ticked() => {
      for (final coin in coins().coins)
        if (coin.selected) coin.id,
    };
    coins().onSelect('sample-change');
    await tester.pump();
    expect(ticked(), {'sample-change'});
    coins().onSelect('sample-savings');
    await tester.pump();
    expect(ticked(), {'sample-change', 'sample-savings'});
    coins().onSelect('sample-change');
    await tester.pump();
    expect(ticked(), {'sample-savings'});
    coins().onSelect('sample-change');
    await tester.pump();
    for (final sweep in [false, true]) {
      (sweep ? coins().onSweep : coins().onSend)();
      await tester.pumpAndSettle();
      expect(_location(tester), '/send');
      final args = GoRouterState.of(
        tester.element(find.byType(SendAddressPage)),
      ).extra;
      expect(
        args,
        isA<SendRouteArgs<DemoWallet>>()
            .having((args) => args.isSweep, 'sweep', sweep)
            .having(
              (args) => args.selectedOutpoints,
              'exactly the ticked coins',
              {
                for (final coin in demoCoins[demoBitcoinWalletId] ?? [])
                  if (coin.id != 'sample-reserve') coin.outpoint,
              },
            ),
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }
    expect(ticked(), {'sample-change', 'sample-savings'});
    coins().onSelect('sample-reserve');
    await tester.pump();
    expect(coins().selection?.canSpend, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('freezing warns only when no spendable coin would remain', (
    tester,
  ) async {
    final entry = entryOf('accounts-coins');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    CoinsPage coins() => tester.widget<CoinsPage>(find.byType(CoinsPage));
    const warning =
        'Freezing these coins will leave you with no spendable balance.';
    coins().onSelect('sample-change');
    await tester.pump();
    coins().onFreeze();
    await tester.pumpAndSettle();
    expect(find.text('Freeze 1 coin?'), findsOneWidget);
    expect(find.text(warning), findsNothing);
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();
    coins().onSelectAll();
    await tester.pump();
    coins().onFreeze();
    await tester.pumpAndSettle();
    expect(find.text('Freeze 2 coins?'), findsOneWidget);
    expect(find.text(warning), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(FreezeConfirmDialog),
        matching: find.text('FREEZE'),
      ),
    );
    await tester.pumpAndSettle();
    final session = AtlasWalletScope.of(tester.element(find.byType(CoinsPage)));
    expect(session.isFrozen(demoBitcoinWalletId, 'sample-savings'), isTrue);
    expect(session.isFrozen(demoBitcoinWalletId, 'sample-change'), isTrue);
    expect(
      find.text('2 coins frozen · excluded from spending'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(coins().selecting, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the Coins sort survives filters and a chip removes only itself',
    (tester) async {
      final entry = entryOf('accounts-coins');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      CoinsPage coins() => tester.widget<CoinsPage>(find.byType(CoinsPage));
      List<String> ids() => [for (final coin in coins().coins) coin.id];
      coins().onSortFilter();
      await tester.pumpAndSettle();
      final sheet = find.byType(BullFilterSheet);
      for (final option in [
        'Smallest',
        'Receive',
        'Unfrozen',
        'Savings',
        'Reserve',
      ]) {
        await tester.tap(
          find.descendant(of: sheet, matching: find.text(option)),
        );
        await tester.pumpAndSettle();
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(ids(), ['sample-savings']);
      expect(coins().activeFilters.map((chip) => chip.facet), [
        CoinsFilterFacet.receive,
        CoinsFilterFacet.unfrozen,
        CoinsFilterFacet.label,
        CoinsFilterFacet.label,
      ]);
      coins().activeFilters[3].onRemove();
      await tester.pumpAndSettle();
      expect(coins().activeFilters.map((chip) => chip.label), [
        null,
        null,
        'Reserve',
      ]);
      coins().activeFilters[0].onRemove();
      await tester.pumpAndSettle();
      expect(coins().activeFilters.map((chip) => chip.facet), [
        CoinsFilterFacet.unfrozen,
        CoinsFilterFacet.label,
      ]);
      coins().activeFilters[1].onRemove();
      await tester.pumpAndSettle();
      coins().activeFilters[0].onRemove();
      await tester.pumpAndSettle();
      // Smallest first, frozen last: the sort outlived every filter.
      expect(ids(), ['sample-change', 'sample-savings', 'sample-reserve']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the Coins states show neither coins nor actions', (
    tester,
  ) async {
    final entry = entryOf('accounts-coins');
    for (final state in ['empty', 'loading', 'error']) {
      await pumpFrame(tester, frameOf(entry.id)(entry));
      final context = tester.element(find.byType(CoinsPage));
      AtlasFixtureVariants.select(context, entry.id, state);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final page = tester.widget<CoinsPage>(find.byType(CoinsPage));
      expect(page.coins, isEmpty, reason: state);
      expect(page.selection, isNull, reason: state);
      expect(find.text('SEND'), findsNothing, reason: state);
      expect(
        find.text('1,178,000 SATS', findRichText: true),
        findsNothing,
        reason: state,
      );
      expect(
        find.text('1,248,000 SATS', findRichText: true),
        findsNothing,
        reason: state,
      );
      expect(page.summary?.totalSat ?? BigInt.zero, BigInt.zero);
    }
  });

  test('every Coins combination spells one registered variant', () {
    final menu = AtlasFixtureVariants.labels['accounts-coins'] ?? {};
    for (final id in menu.keys) {
      expect(AtlasFixtureVariants.isRegistered('accounts-coins', id), isTrue);
      final variant = coinsVariantOf(id);
      expect(variant, isNotNull, reason: id);
      if (variant != null && id.startsWith(coinsVariantPrefix)) {
        expect(coinsVariantId(variant.picked, variant.choice), id);
      }
    }
    for (final id in [
      'coins:',
      'coins:pick=nothing',
      'coins:pick=sample-savings+sample-change',
      'coins:sort=0',
      'coins:sort=9',
      'coins:keychain=3',
      'coins:labels=Unknown',
      'coins:frozen=1;sort=1',
      'unknown',
    ]) {
      expect(AtlasFixtureVariants.isRegistered('accounts-coins', id), isFalse);
    }
  });

  test('the Coins subtotals equal the sum of the coins they name', () {
    for (final entry in demoCoins.entries) {
      final coins = entry.value;
      for (var mask = 1; mask < (1 << coins.length); mask++) {
        final named = [
          for (var i = 0; i < coins.length; i++)
            if (mask & (1 << i) != 0) coins[i],
        ];
        expect(
          coinsSubtotal([for (final coin in named) coin.id]),
          BigInt.from(named.fold<int>(0, (sum, coin) => sum + coin.sats)),
          reason: '${entry.key} $mask',
        );
      }
    }
  });

  testWidgets('only wallet transactions offer an address explorer action', (
    tester,
  ) async {
    final entry = entryOf('activity-transaction');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final details = find.byType(TransactionDetailsViewPage);
    final router = GoRouter.of(tester.element(details));

    for (final orderId in [null, 'atlas-buy', 'atlas-sell']) {
      if (orderId != null) {
        router.go(
          AtlasLink.locationOf(
            'activity-order',
            pathParameters: {'orderId': orderId},
          ),
        );
        await tester.pumpAndSettle();
      }
      final address = find.byWidgetPredicate(
        (widget) =>
            widget is BullValueLink && widget.value == activitySampleAddress,
      );
      await tester.ensureVisible(address);
      await tester.tap(address);
      await tester.pumpAndSettle();
      final sheet = find.byType(BullSheetContent);
      expect(
        find.widgetWithText(SelectableText, activitySampleAddress),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('View in explorer')),
        orderId == null ? findsOneWidget : findsNothing,
        reason: orderId ?? 'Wallet transaction',
      );
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('exchange history filters its orders without an export action', (
    tester,
  ) async {
    final entry = entryOf('activity-exchange');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final sell = find.byKey(const ValueKey('atlas-sell'));
    final buy = find.byKey(const ValueKey('atlas-buy'));
    expect(sell, findsOneWidget);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(find.byType(BullMultiSegmented), findsAtLeastNWidgets(1));
    await tester.tap(find.text('Buy').last);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(sell, findsNothing);
    expect(buy, findsOneWidget);
    await tester.tap(buy);
    await tester.pumpAndSettle();
    expect(_location(tester), '/transaction/order/atlas-buy');
    expect(find.text('BOUGHT BITCOIN'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transactions/exchange');

    expect(find.byTooltip('Export CSV'), findsNothing);
    expect(sell, findsNothing);
  });

  testWidgets('the ready PIN fixture opens the wallet home on submit', (
    tester,
  ) async {
    await pumpVariant(tester, 'start-app-unlock', 'ready');
    await tester.tap(find.text('UNLOCK'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('the backup options link to their flows and lift their sheet', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('backup-options')(entryOf('backup-options')),
    );

    await tester.tap(find.text('Physical backup'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-from-physical');
    expect(find.byType(OnboardingPhysicalRecoveryPage), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Encrypted vault'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/recoverbull-flows');
  });

  testWidgets('the settings hub opens the entries its rows name', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));
    final hub = tester.widget<SettingsHubPage>(find.byType(SettingsHubPage));
    expect(hub.entries.map((entry) => entry.title), [
      'App',
      'Backup',
      'Wallet',
      'Exchange',
      'Status',
      'About',
    ]);
    expect(hub.entries[1].icon, Icons.shield_outlined);
    expect(hub.entries[4].icon, Icons.monitor_heart_outlined);
    expect(find.text('Degraded'), findsOneWidget);
    expect(hub.onCopyVersion, isNotNull);
    final clipboard = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.longPress(find.text('27.01.0'));
    expect(clipboard.single.arguments, {'text': '27.01.0'});

    await tester.tap(find.text('Status'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/service-status');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Search settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/search');
    expect(tester.takeException(), isNull);
  });

  for (final (hubRow, parent, row, destination) in [
    ('App', 'settings-app', 'Permissions', 'settings-permissions'),
    ('App', 'settings-app', 'Tor', 'settings-tor'),
    ('App', 'settings-app', 'Shortcuts', 'settings-shortcuts'),
    ('Wallet', 'settings-wallet', 'Electrum servers', 'settings-electrum'),
    ('Wallet', 'settings-wallet', 'Mempool server', 'settings-mempool'),
  ]) {
    testWidgets('settings links $row and keeps the previous phone screen', (
      tester,
    ) async {
      await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));
      await tester.tap(find.text(hubRow));
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(parent).path);
      final link = find.text(row);
      await tester.ensureVisible(link);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(destination).path);
      final dismissTooltip = destination == 'settings-shortcuts'
          ? 'Close'
          : 'Back';
      await tester.tap(find.byTooltip(dismissTooltip));
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(parent).path);
    });
  }

  testWidgets('Wallet Settings opens Payjoin and Advanced, then pops both', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));
    await tester.tap(find.text('Wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payjoin'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-payjoin').path);
    await tester.tap(find.text('Advanced Payjoin Settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-payjoin-advanced').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-payjoin').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-wallet').path);
  });

  testWidgets('Payjoin atlas discloses both UTXO risks and requires OK', (
    tester,
  ) async {
    const id = 'settings-payjoin';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.tap(find.text('Payjoin disclaimer'));
    await tester.pumpAndSettle();

    final disclaimer = find.byType(PayjoinDisclaimerContent);
    expect(disclaimer, findsOneWidget);
    expect(find.textContaining('reveals one of your UTXOs'), findsOneWidget);
    expect(
      find.textContaining('revealed to the payjoin directory'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(disclaimer, findsNothing);

    await tester.tap(find.text('Payjoin disclaimer'));
    await tester.pumpAndSettle();
    expect(disclaimer, findsOneWidget);

    final ok = find.text('OK');
    await tester.ensureVisible(ok);
    await tester.tap(ok);
    await tester.pumpAndSettle();
    expect(disclaimer, findsNothing);
  });

  testWidgets('enabling Payjoin receive asks for consent only the first time', (
    tester,
  ) async {
    const id = 'settings-payjoin';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final page = find.byType(PayjoinSettingsPage);
    bool receiveEnabled() =>
        tester.widget<PayjoinSettingsPage>(page).users.last.enabled;
    final receive = find.descendant(
      of: find
          .ancestor(
            of: find.text('Receive'),
            matching: find.byType(BullListRow),
          )
          .first,
      matching: find.byType(Switch),
    );
    await tester.tap(receive);
    await tester.pumpAndSettle();
    expect(find.byType(PayjoinDisclaimerContent), findsOneWidget);
    expect(
      tester
          .widget<PayjoinSettingsPage>(
            find.byType(PayjoinSettingsPage, skipOffstage: false),
          )
          .users
          .last
          .enabled,
      isFalse,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(receiveEnabled(), isTrue);
    await tester.tap(receive);
    await tester.pumpAndSettle();
    expect(receiveEnabled(), isFalse);
    await tester.tap(receive);
    await tester.pumpAndSettle();
    expect(find.byType(PayjoinDisclaimerContent), findsNothing);
    expect(receiveEnabled(), isTrue);
  });

  testWidgets('Payjoin atlas rejects minimum amounts above the app ceiling', (
    tester,
  ) async {
    const id = 'settings-payjoin-advanced';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final minimum = find.byType(TextField).first;
    final error = find.text('Must be between 1000 and 21000000 sats');
    await tester.enterText(minimum, '21000001');
    await tester.pump();
    expect(error, findsOneWidget);
    await tester.enterText(minimum, '21000000');
    await tester.pump();
    expect(error, findsNothing);
  });

  for (final (id, heading, hosts, liquid) in [
    (
      'settings-electrum',
      'IN USE',
      ['fulcrum.bullbitcoin.com:50002', 'wes.bullbitcoin.com:50002'],
      'les.bullbitcoin.com:995',
    ),
    (
      'settings-mempool',
      'IN USE',
      ['mempool.bullbitcoin.com'],
      'liquid.bullbitcoin.com',
    ),
  ]) {
    testWidgets('$id default server follows the app layout', (tester) async {
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      final tiles = find.byType(NetworkServerTile);
      final tile = tiles.first;
      final button = find.byType(NetworkAddServerButton);
      expect(
        tester
            .widgetList<NetworkServerTile>(tiles)
            .map((tile) => tile.server.host),
        hosts,
      );
      expect(tester.getRect(tile).left, 20);
      expect(tester.getSize(tile).width, 350);
      expect(
        tester.getBottomLeft(find.text(heading)).dy + 8,
        tester.getTopLeft(tile).dy,
      );
      expect(tester.getRect(button).left, 20);
      expect(tester.getSize(button).width, 350);
      await tester.tap(find.text('LIQUID'));
      await tester.pumpAndSettle();
      expect(tester.widget<NetworkServerTile>(tiles).server.host, liquid);
    });
  }

  testWidgets('service status atlas preserves the app row sequence', (
    tester,
  ) async {
    const id = 'settings-service-status';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final rows = tester.widgetList<ServiceStatusRow>(
      find.byType(ServiceStatusRow),
    );
    expect(rows.map((row) => row.label), [
      'Internet',
      'Bitcoin',
      'Liquid',
      'Payjoin',
      'Exchange rates',
      'Mempool',
      'Tor',
      'RecoverBull',
    ]);
    expect(rows.map((row) => row.status), [
      'Online',
      'Online',
      'Online',
      'Online',
      'Online',
      'Online',
      'Offline',
      'Online',
    ]);
    expect(find.text('Last checked: 09:43'), findsOneWidget);
  });

  testWidgets('logs atlas uses the app row order and severity colors', (
    tester,
  ) async {
    const id = 'settings-logs';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    expect(find.text('Showing 3 of 3 logs'), findsOneWidget);
    final rows = tester.widgetList<LogLine>(find.byType(LogLine));
    expect(rows.map((row) => row.text), [
      '2026-12-09T09:44:18Z | CONFIG | Preferences loaded',
      '2026-12-09T09:43:02Z | WARNING | Tor connection unavailable',
      '2026-12-09T09:42:14Z | FINE | Wallet sync completed',
    ]);
    final context = tester.element(find.byType(LogsList));
    expect(rows.map((row) => row.severityColor), [
      context.bull.textMuted,
      context.bull.warning,
      context.bull.success,
    ]);
  });

  testWidgets('logs filters, shares and deletes through the app sheets', (
    tester,
  ) async {
    const id = 'settings-logs';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.tap(find.byTooltip('Filter logs'));
    await tester.pumpAndSettle();
    expect(find.byType(BullFilterSheet), findsOneWidget);
    expect(find.text('FILTER BY DATE'), findsOneWidget);
    await tester.tap(find.text('WARNING'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('logs-search')),
      'nonexistent',
    );
    int lineCount() => tester
        .widget<LogsList>(find.byType(LogsList, skipOffstage: false))
        .lineCount;
    await tester.pump(const Duration(milliseconds: 119));
    expect(lineCount(), 1);
    await tester.pump(const Duration(milliseconds: 1));
    expect(lineCount(), 0);
    await tester.enterText(
      find.byKey(const ValueKey('logs-search')),
      '| warning |',
    );
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 of 3 logs'), findsOneWidget);

    await tester.tap(find.byTooltip('Share'));
    await tester.pumpAndSettle();
    expect(find.byType(LogsShareContent), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    final confirm = find.byType(LogsDeleteContent);
    expect(confirm, findsOneWidget);
    await tester.tap(
      find.descendant(of: confirm, matching: find.text('DELETE')),
    );
    await tester.pumpAndSettle();
    expect(find.text('No logs yet'), findsOneWidget);
    expect(find.text('Logs deleted'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('fee source atlas shows Mempool first and selected by default', (
    tester,
  ) async {
    const id = 'tools-fee-source';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final electrum = find.text('Fee estimate from your Electrum server.');
    final mempool = find.text(
      'Live fee rates from your Mempool server (Wallet › Servers).',
    );
    expect(
      tester.getTopLeft(mempool).dy,
      lessThan(tester.getTopLeft(electrum).dy),
    );
    final page = find.byType(FeeSourcePage);
    expect(
      tester
          .widget<FeeSourcePage>(page)
          .options
          .map((option) => option.selected),
      [true, false],
    );
    await tester.tap(find.text('Electrum'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FeeSourcePage>(page)
          .options
          .map((option) => option.selected),
      [false, true],
    );
  });

  testWidgets(
    'server fixture shows a simulator notice for unpersisted changes',
    (tester) async {
      const id = 'settings-electrum';
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      for (final host in [
        'electrum-one.example:50002',
        'electrum-two.example:50002',
      ]) {
        await tester.tap(find.bySemanticsLabel('Add Custom Server'));
        await tester.pumpAndSettle();
        expect(find.byType(ElectrumAddServerSheet), findsOneWidget);
        await tester.enterText(find.byType(TextFormField), host);
        await tester.pump();
        await tester.tap(find.text('ADD SERVER'));
        await tester.pumpAndSettle();
      }
      final notice = find.text('Server changes are not applied in the atlas.');
      expect(
        find.descendant(of: find.byType(SnackBar), matching: notice),
        findsOneWidget,
      );
      final tiles = find.byType(NetworkServerTile);
      final servers = tester
          .widgetList<NetworkServerTile>(tiles)
          .map((tile) => tile.server)
          .toList();
      expect(servers.map((server) => server.disabled), [
        false,
        false,
        true,
        true,
      ]);
      expect(find.text('Not Used'), findsNWidgets(2));
      final list = tester.widget<ElectrumServerListContent>(
        find.byType(ElectrumServerListContent),
      );
      list.onReorder(0, 2);
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<NetworkServerTile>(tiles)
            .map((tile) => tile.server.host)
            .take(2),
        ['electrum-two.example:50002', 'electrum-one.example:50002'],
      );
      await tester.tap(find.byTooltip('Delete').first);
      await tester.pumpAndSettle();
      expect(find.text('Delete Custom Server'), findsOneWidget);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
      expect(tiles, findsNWidgets(4));
      await tester.tap(find.byTooltip('Delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('DELETE'));
      await tester.pumpAndSettle();
      expect(tiles, findsNWidgets(3));
    },
  );

  testWidgets('Electrum distinguishes onion encryption from TLS', (
    tester,
  ) async {
    const id = 'settings-electrum';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    Finder tileFor(String host) => find.byWidgetPredicate(
      (widget) => widget is NetworkServerTile && widget.server.host == host,
    );

    for (final (host, encrypted, badge) in [
      ('hidden.onion:50002', true, 'Encrypted'),
      ('node.example:50002', false, 'Unencrypted'),
    ]) {
      await tester.tap(find.bySemanticsLabel('Add Custom Server'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '$host:t');
      await tester.pumpAndSettle();
      final ssl = find.byType(NetworkServerEncryptionOption);
      expect(tester.widget<NetworkServerEncryptionOption>(ssl).value, isFalse);
      await tester.tap(find.text('ADD SERVER'));
      await tester.pumpAndSettle();

      final tile = tileFor(host);
      expect(
        find.descendant(of: tile, matching: find.text(badge)),
        findsOneWidget,
      );
      expect(
        tester.widget<NetworkServerTile>(tile).server.encrypted,
        encrypted,
      );
    }

    final onion = tileFor('hidden.onion:50002');
    await tester.tap(
      find.descendant(of: onion, matching: find.byTooltip('Delete')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('tcp://hidden.onion:50002'), findsOneWidget);
  });

  testWidgets('shortcuts fixture uses the app editor face and empty slot', (
    tester,
  ) async {
    const id = 'settings-shortcuts';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final semantics = tester.ensureSemantics();
    try {
      final faces = find.byType(ShortcutsEditorFace);
      List<String> actionLabels() => tester
          .widgetList<ShortcutsEditorFace>(faces)
          .map((face) => face.label)
          .toList();
      final defaults = actionLabels();
      expect(defaults, [
        'Activity',
        'Swap',
        'Exchange',
        'More',
        'Pay',
        'Hide',
        'Map',
      ]);
      final activity = tester.getSemantics(find.bySemanticsLabel('Activity'));
      final move = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Move to More'),
      );
      final moveDown = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Move down'),
      );
      expect(
        activity.getSemanticsData().customSemanticsActionIds,
        containsAll([move, moveDown]),
      );
      activity.owner?.performAction(
        activity.id,
        SemanticsAction.customAction,
        move,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsEditorEmptySlot), findsOneWidget);
      final customized = actionLabels();
      expect(customized, isNot(defaults));
      await tester.tap(find.text('RESTORE DEFAULTS'));
      await tester.pump();
      expect(find.byType(BullConfirmDialog), findsNothing);
      expect(find.byType(ShortcutsEditorEmptySlot), findsNothing);
      expect(actionLabels(), defaults);
      await tester.pumpAndSettle();
      expect(find.text('Default actions restored.'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.byType(ShortcutsEditorEmptySlot), findsOneWidget);
      expect(actionLabels(), customized);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Mempool uses the shared custom server sheet and confirmation', (
    tester,
  ) async {
    const id = 'settings-mempool';
    Iterable<String> serverTitles() => tester
        .widgetList<NetworkServerTile>(find.byType(NetworkServerTile))
        .map((tile) => tile.server.host);
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.tap(find.bySemanticsLabel('Add Custom Server'));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkServerIntroduction), findsOneWidget);
    final url = find.byType(NetworkServerUrlField);
    final ssl = find.byType(NetworkServerEncryptionOption);
    expect(
      tester.getTopLeft(ssl).dy,
      tester.getBottomLeft(url).dy + BullSpacing.md,
    );
    expect(
      find.descendant(of: ssl, matching: find.byType(BullSwitchField)),
      findsOneWidget,
    );
    expect(find.byType(NetworkServerHelp), findsNothing);
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter a server URL'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'not-a-domain');
    await tester.pump();
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(
      find.text('Invalid server URL. Enter a valid domain or IP address.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byType(TextFormField),
      'http://mempool.example',
    );
    await tester.pumpAndSettle();
    expect(tester.widget<NetworkServerEncryptionOption>(ssl).value, isFalse);
    expect(find.textContaining('(Auto-detected)'), findsOneWidget);
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(find.text('Not Used'), findsOneWidget);
    expect(serverTitles(), ['mempool.example', 'mempool.bullbitcoin.com']);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Custom Server?'), findsOneWidget);
    await tester.tap(find.text('DELETE'));
    await tester.pumpAndSettle();
    expect(serverTitles(), ['mempool.bullbitcoin.com']);
    expect(find.text('Not Used'), findsNothing);
    expect(find.bySemanticsLabel('Add Custom Server'), findsOneWidget);
  });

  testWidgets(
    'Electrum uses native server validation, Tor and advanced settings',
    (tester) async {
      const id = 'settings-electrum';
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      await tester.tap(find.bySemanticsLabel('Add Custom Server'));
      await tester.pumpAndSettle();
      final field = find.byType(TextFormField);
      final add = find.text('ADD SERVER');
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text("This field can't be empty"), findsOneWidget);
      await tester.enterText(field, 'ssl://node.example:50002');
      await tester.pump();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        find.text('Do not include protocol (ssl:// or tcp://).'),
        findsOneWidget,
      );
      await tester.enterText(field, 'node.example');
      await tester.pump();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        find.text('Use host:port format (e.g., example.com:50001)'),
        findsOneWidget,
      );
      final ssl = find.byType(NetworkServerEncryptionOption);
      NetworkServerEncryptionOption encryption() =>
          tester.widget<NetworkServerEncryptionOption>(ssl);
      await tester.enterText(field, 'node.example:50002:t');
      await tester.pumpAndSettle();
      expect(encryption().value, isFalse);
      expect(encryption().onChanged, isNotNull);
      expect(find.text('(Auto-detected)'), findsOneWidget);
      await tester.enterText(field, 'hidden.onion:50002:s');
      await tester.pumpAndSettle();
      expect(encryption().value, isFalse);
      expect(encryption().onChanged, isNull);
      expect(
        find.text('This .onion server is routed through Tor.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Tor'));
      await tester.pumpAndSettle();
      expect(find.byType(TorSettingsSheet), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('hidden.onion:50002:s'), findsOneWidget);
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      final advanced = find.text('Advanced Options');
      await tester.tap(advanced);
      await tester.pumpAndSettle();
      expect(find.byType(ElectrumAdvancedSheet), findsOneWidget);
      expect(find.text('Tor'), findsOneWidget);
      expect(find.text('Validate Domain'), findsOneWidget);
      final option = find.byType(TextField);
      expect(option, findsNWidgets(3));
      await tester.enterText(option.at(1), '0');
      await tester.pumpAndSettle();
      expect(find.text('Timeout must be positive'), findsOneWidget);
      await tester.tap(find.text('RESET'));
      await tester.pumpAndSettle();
      expect(find.text('5'), findsNWidgets(2));
      await tester.enterText(option.at(1), '15');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();
      expect(find.byType(ElectrumAdvancedSheet), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(advanced);
      await tester.pumpAndSettle();
      expect(find.text('15'), findsOneWidget);
    },
  );

  for (final (id, labels) in [
    (
      'settings-app',
      [
        'Language',
        'Currency',
        'Bitcoin unit',
        'Amount input',
        'Shortcuts',
        'PIN',
        'Screen Privacy',
        'Tor',
        'Permissions',
        'Dark Mode',
        'Payment animations',
      ],
    ),
    (
      'settings-wallet',
      [
        'Add a wallet',
        'Broadcast a transaction',
        'Fee estimates',
        'Payjoin',
        'Swaps',
        'Electrum servers',
        'Mempool server',
      ],
    ),
  ]) {
    testWidgets('$id shares the app settings row sequence', (tester) async {
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      final rows = tester.widgetList<SettingsListRow>(
        find.byType(SettingsListRow),
      );
      expect(rows.map((row) => row.title), labels);
    });
  }

  testWidgets(
    'permissions atlas preserves app consent and background sections',
    (tester) async {
      const id = 'settings-permissions';
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      final row = find.widgetWithText(
        PermissionConsentRow,
        'Send error reports',
      );
      final consent = tester.widget<PermissionConsentRow>(row);
      expect(
        (consent.title, consent.subtitle, consent.value),
        (
          'Send error reports',
          'Send anonymized error reports and diagnostic logs to help fix issues.',
          false,
        ),
      );
      expect(
        tester.getTopLeft(row).dy,
        greaterThan(
          tester.getTopLeft(find.byType(BackgroundPermissionsSection)).dy,
        ),
      );
      final toggle = find.descendant(of: row, matching: find.byType(Switch));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Error Reporting Program'), findsOneWidget);
      await tester.tap(find.text('ACCEPT'));
      await tester.pumpAndSettle();
      expect(find.text('Restart required'), findsOneWidget);
      await tester.tap(find.text('CLOSE THE APP'));
      await tester.pumpAndSettle();
      expect(tester.widget<PermissionConsentRow>(row).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Restart required'), findsOneWidget);
      await tester.tap(find.text('CLOSE THE APP'));
      await tester.pumpAndSettle();
      expect(tester.widget<PermissionConsentRow>(row).value, isFalse);
      final statistics = find.widgetWithText(
        PermissionConsentRow,
        'Share usage statistics',
      );
      await tester.tap(
        find.descendant(of: statistics, matching: find.byType(Switch)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Close and reopen the app to apply this change.'),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('Settings search opens Logs and restores the query on Back', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));
    await tester.tap(find.byTooltip('Search settings'));
    await tester.pumpAndSettle();
    final input = find.byKey(const Key('settings-search-field'));
    await tester.enterText(input, 'logs');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Logs'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-logs').path);
    expect(find.byTooltip('Filter logs'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-search').path);
    expect(tester.widget<TextField>(input).controller?.text, 'logs');
    expect(find.text('Logs'), findsOneWidget);
  });

  testWidgets('Settings search opens the generated Broadcast destination', (
    tester,
  ) async {
    final search = entryOf('settings-search');
    await pumpFrame(tester, frameOf(search.id)(search));
    await tester.enterText(
      find.byKey(const Key('settings-search-field')),
      'PSBT',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Broadcast a transaction'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-broadcast').path);
    expect(find.byType(BroadcastSignedTxPage), findsOneWidget);
  });

  testWidgets('Settings search folds accents and ranks titles above keywords', (
    tester,
  ) async {
    const id = 'settings-search';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final page = tester.widget<SettingsSearchPage>(
      find.byType(SettingsSearchPage),
    );
    expect(page.search('quick actions').map((result) => result.title), [
      'Shortcuts',
    ]);
    expect(page.search('sécurity').first.title, 'PIN');
    expect(page.search('mempool').map((result) => result.title), [
      'Mempool server',
      'Fee estimates',
    ]);
    for (final term in ['autoswap', 'swap restore']) {
      expect(page.search(term).map((result) => result.id), [
        'move-swap-settings',
      ]);
    }
    final input = find.byKey(const Key('settings-search-field'));
    await tester.enterText(input, 'sécurity');
    await tester.pumpAndSettle();
    await tester.tap(find.text('PIN'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('start-pin-settings').path);
  });

  testWidgets('a directly opened Settings page falls back to the hub on Back', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('settings-permissions')(entryOf('settings-permissions')),
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-hub').path);
  });

  for (final (id, labels) in [
    (
      'settings-permissions',
      [
        'PERMISSIONS',
        'Share usage statistics',
        'Send error reports',
        'Background Tasks',
        'Notifications',
        'OPEN SYSTEM SETTINGS',
      ],
    ),
    (
      'settings-tor',
      [
        'TOR SETTINGS',
        'CONNECTION',
        'Tor is ready',
        'Active transport: Direct',
        'SETTINGS',
        'External proxy (Orbot)',
        'Connection method',
        'Automatic',
      ],
    ),
    ('settings-logs', ['Logs', 'Showing 3 of 3 logs', 'Wrap all']),
  ]) {
    testWidgets('$id renders the app labels in English', (tester) async {
      await pumpFrame(tester, frameOf(id)(entryOf(id)));
      for (final label in labels) {
        expect(find.text(label), findsOneWidget);
      }
    });
  }

  testWidgets('Tor atlas opens the transport and external proxy sheets', (
    tester,
  ) async {
    const id = 'settings-tor';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.tap(find.text('Connection method'));
    await tester.pumpAndSettle();
    expect(find.text('Automatic · recommended'), findsOneWidget);
    expect(
      find.text(
        'Uses volunteer Snowflake proxies to reach Tor from a filtered network.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Snowflake'));
    await tester.pumpAndSettle();
    expect(find.text('Snowflake'), findsOneWidget);
    expect(find.text('Active transport: Snowflake'), findsOneWidget);

    await tester.tap(find.text('External proxy (Orbot)'));
    await tester.pumpAndSettle();
    expect(find.text('SOCKS5 port'), findsOneWidget);
    expect(
      find.text('Orbot’s VPN mode can route all app traffic through Tor.'),
      findsOneWidget,
    );
    await tester.tap(find.text('SOCKS5 port'));
    await tester.pumpAndSettle();
    final port = find.byType(TorPortInputSheet);
    final savePort = find.descendant(of: port, matching: find.text('SAVE'));
    await tester.enterText(find.byType(TextFormField), '65536');
    await tester.tap(savePort);
    await tester.pumpAndSettle();
    expect(find.text('Port must be between 1 and 65535'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '9150');
    await tester.tap(savePort);
    await tester.pumpAndSettle();
    expect(find.text('9150'), findsOneWidget);
    await tester.tap(find.text('Orbot'));
    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    expect(find.text('Proxy not checked'), findsOneWidget);
    expect(find.text('Orbot · Port: 9150'), findsOneWidget);
    expect(find.text('VERIFY'), findsOneWidget);
    expect(find.text('Connection method'), findsNothing);
  });

  testWidgets('Regtest wallet settings keeps swaps but no Ark entry', (
    tester,
  ) async {
    const source = 'settings-wallet';
    await pumpFrame(
      tester,
      SettingsWalletFrame(
        entry: entryOf(source),
        network: SettingsWalletFrame.networkFromUri(
          Uri.parse('?entry=settings-wallet&walletNetwork=regtest'),
        ),
      ),
    );
    for (final label in ['Auto Swap', 'Mempool server', 'Fee estimates']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('Routing, recovery'), findsNothing);
    expect(find.text('Ark'), findsNothing);
    final swaps = find.text('Swaps');
    await tester.ensureVisible(swaps);
    await tester.tap(swaps);
    await tester.pumpAndSettle();
    expect(find.byType(SwapsSettingsPage), findsOneWidget);
    expect(find.text('Auto swap'), findsNothing);
    expect(find.text('Recover a swap'), findsOneWidget);
  });

  testWidgets('Danger Zone exposes Ark on Regtest and keeps its route', (
    tester,
  ) async {
    const source = 'settings-danger-zone';
    final ark = find.text('Ark');
    await pumpFrame(tester, frameOf(source)(entryOf(source)));
    expect(ark, findsNothing);
    await tester.tap(find.byTooltip('Network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Regtest'));
    await tester.pumpAndSettle();
    expect(find.text('Silent Payments'), findsNothing);
    expect(
      tester.getTopLeft(ark).dy,
      lessThan(tester.getTopLeft(find.text('Data backup')).dy),
    );
    await tester.tap(ark);
    await tester.pumpAndSettle();
    expect(find.byType(ArkSettingsPage), findsOneWidget);
    expect(_location(tester), entryOf('ark-root').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf(source).path);
  });

  testWidgets('Danger Zone disables Ark navigation, not its switch', (
    tester,
  ) async {
    const source = 'settings-danger-zone';
    await pumpFrame(tester, frameOf(source)(entryOf(source)));
    await tester.tap(find.byTooltip('Network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Regtest'));
    await tester.pumpAndSettle();
    final toggle = find.byWidgetPredicate(
      (widget) => widget is BullSwitch && widget.semanticLabel == 'Ark',
    );
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<BullSwitch>(toggle).value, false);
    await tester.tap(find.text('Ark'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf(source).path);
  });

  for (final (fixture, target, page) in [
    ('silent-unconfigured', 'tools-sp-setup', SpSetupPage),
    ('silent-configured', 'tools-sp-wallet-detail', SpWalletDetailPage),
  ]) {
    testWidgets('Danger Zone opens the Silent Payments family: $fixture', (
      tester,
    ) async {
      const source = 'settings-danger-zone';
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {source: fixture},
          onSelected: (_, _) {},
          child: frameOf(source)(entryOf(source)),
        ),
      );
      final row = find.text('Silent Payments');
      expect(row, findsOneWidget);
      expect(find.text('Create Silent Payments Wallet'), findsNothing);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget);
      expect(_location(tester), entryOf(target).path);
    });
  }

  for (final (id, findControl, targetId, targetPage) in [
    (
      'receive-lightning-qr',
      () => find.bySemanticsLabel(RegExp(r'^Edit amount')),
      'receive-lightning',
      ReceiveAmountPage,
    ),
    (
      'receive-liquid',
      () => find.text('LIGHTNING'),
      'receive-lightning',
      ReceiveAmountPage,
    ),
  ]) {
    testWidgets('$id replaces its route and Back returns to the wallet', (
      tester,
    ) async {
      final entry = entryOf(id);
      await pumpFrame(tester, frameOf(id)(entry));
      await tester.pumpAndSettle();
      expect(_location(tester), entry.path);
      // The kit's top bar renders titles in caps and keeps the original
      // casing in semantics.
      expect(find.text('RECEIVE'), findsOneWidget);

      if (id == 'receive-liquid') {
        final liquid = tester.getSemantics(find.bySemanticsLabel('Liquid'));
        expect(
          liquid.getSemanticsData().flagsCollection.isSelected.toBoolOrNull(),
          isTrue,
        );
      }
      final control = findControl();
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(targetId).path);
      expect(find.byType(targetPage), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf('home-wallet').path);
      expect(find.byType(WalletHomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Bitcoin entry keeps its network choices through Lightning invoicing',
    (tester) async {
      await pumpFrame(
        tester,
        frameOf('receive-bitcoin')(entryOf('receive-bitcoin')),
      );
      await tester.tap(find.text('LIGHTNING'));
      await tester.pumpAndSettle();
      expect(find.text('BITCOIN'), findsOneWidget);
      expect(find.text('LIQUID'), findsNothing);
      await tester.enterText(find.byType(EditableText), '25000');
      await tester.pump();
      await tester.tap(find.text('CREATE INVOICE'));
      await tester.pumpAndSettle();
      expect(find.text('BITCOIN'), findsOneWidget);
      expect(find.text('LIQUID'), findsNothing);
      await tester.tap(find.text('BITCOIN'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/receive/bitcoin');
    },
  );

  // [settle] is false while a shimmer placeholder animates without end.
  Future<void> selectVariant(
    WidgetTester tester,
    String label, {
    bool settle = true,
  }) async {
    Future<void> advance() => settle
        ? tester.pumpAndSettle()
        : tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byType(DropdownButton<String>));
    await advance();
    await tester.tap(find.text(label).last);
    await advance();
  }

  BullButton createInvoice(WidgetTester tester) => tester.widget<BullButton>(
    find.widgetWithText(BullButton, 'CREATE INVOICE'),
  );

  testWidgets('Lightning variants from the selector drive the amount page', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    // The first variant is a payable 25,000 sats.
    expect(createInvoice(tester).disabled, isFalse);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '25,000',
    );
    await selectVariant(tester, 'No amount');
    expect(createInvoice(tester).disabled, isTrue);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      isEmpty,
    );
    for (final (variant, warning) in [
      ('Below the minimum', 'Enter at least 1,000 sats'),
      ('Above the maximum', 'Enter no more than 1,000,000 sats'),
    ]) {
      await selectVariant(tester, variant);
      expect(find.text(warning), findsOneWidget);
      expect(find.text('Min 1,000 sats · Max 1,000,000 sats'), findsOneWidget);
      expect(createInvoice(tester).disabled, isTrue);
    }
    await selectVariant(tester, 'Amount ready');
    expect(createInvoice(tester).disabled, isFalse);
  });

  testWidgets('the Lightning amount is the screen, as in the app', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(find.byType(ReceiveAmountField), findsOneWidget);
  });

  testWidgets('the 1,000-sat invoice warns before exposing the QR', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning-qr');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    await selectVariant(tester, 'Minimum amount');
    final qr = find.bySemanticsLabel('QR code');
    expect(qr, findsNothing);
    expect(find.text('High fee warning'), findsOneWidget);
    expect(
      find.text('Total fee is 15.30% of the amount you are receiving'),
      findsOneWidget,
    );
    await tester.tap(find.text('SHOW INVOICE ANYWAY'));
    await tester.pumpAndSettle();
    expect(qr, findsOneWidget);
    expect(find.text('847 SATS', findRichText: true), findsOneWidget);
    expect(find.text('High fee warning'), findsOneWidget);
  });

  testWidgets('a confirmed high fee QR is restored for the next invoice', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning-qr');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    final qr = find.bySemanticsLabel('QR code');
    expect(qr, findsOneWidget);
    await selectVariant(tester, 'High provider fee');
    expect(qr, findsNothing);
    await tester.tap(find.text('SHOW INVOICE ANYWAY'));
    await tester.pumpAndSettle();
    expect(qr, findsOneWidget);
    await selectVariant(tester, 'Minimum amount');
    // Each invoice has its own acknowledgment, so the new one is held back.
    expect(qr, findsNothing);
    await selectVariant(tester, 'Standard fees');
    expect(qr, findsOneWidget);
    expect(find.text('High fee warning'), findsNothing);
  });

  testWidgets('the on-chain QR is held back, confirmed and then restored', (
    tester,
  ) async {
    for (final (id, first) in [
      ('receive-bitcoin', receiveBitcoinAddresses.first),
      ('receive-liquid', receiveLiquidAddresses.first),
    ]) {
      final entry = entryOf(id);
      await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
      ReceiveQrPage page() =>
          tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage));
      expect(page().qrPayload, first);
      await selectVariant(tester, 'Amount being typed', settle: false);
      // The typed amount is not confirmed yet: no QR is drawn.
      expect(page().qrPayload, isEmpty);
      expect(find.byType(BullQrCode), findsNothing);
      await selectVariant(tester, 'Amount confirmed', settle: false);
      await tester.pumpAndSettle();
      final request = Uri.parse(page().qrPayload);
      expect(request.path, first);
      expect(request.queryParameters['amount'], '0.00001');
      expect(
        request.scheme,
        id == 'receive-liquid' ? 'liquidnetwork' : 'bitcoin',
      );
      expect(find.byType(BullQrCode), findsOneWidget);
      // The row shows the confirmed amount and editing it starts from there.
      await tester.tap(find.text('MORE OPTIONS'));
      await tester.pumpAndSettle();
      final row = find.byType(ReceiveAmountRequestRow);
      expect(tester.widget<ReceiveAmountRequestRow>(row).sats, 1000);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byType(ReceiveAmountRequestSheet),
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        '1,000',
      );
      // Closed as DONE does, which the framed pane pushes below the screen.
      Navigator.of(tester.element(find.byType(ReceiveAmountRequestSheet)))
          .pop();
      await tester.pumpAndSettle();
      expect(find.byType(ReceiveAmountRequestSheet), findsNothing);
      // A new address keeps the amount that was asked for.
      await tester.ensureVisible(find.byTooltip('New address'));
      await tester.tap(find.byTooltip('New address'));
      await tester.pumpAndSettle();
      final rotated = Uri.parse(page().qrPayload);
      expect(rotated.path, isNot(first));
      expect(rotated.queryParameters['amount'], '0.00001');
      expect(tester.widget<ReceiveAmountRequestRow>(row).sats, 1000);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await selectVariant(tester, 'First address');
      expect(page().qrPayload, first);
      expect(find.byType(BullQrCode), findsOneWidget);
    }
  });

  testWidgets('a note stays out of the request, with Payjoin, or is rejected', (
    tester,
  ) async {
    final entry = entryOf('receive-bitcoin');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    // Tall enough for the Payjoin consent dialog to be fully reachable.
    tester.view.physicalSize = const Size(390, 1400);
    await tester.pumpAndSettle();
    ReceiveQrPage page() =>
        tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage));
    String noteField() => tester
        .widget<EditableText>(
          find.descendant(
            of: find.byType(ReceiveAdvancedSettingsSheet),
            matching: find.byType(EditableText),
          ),
        )
        .controller
        .text;
    Future<void> openOptions() async {
      final more = find.text('MORE OPTIONS');
      if (more.evaluate().isEmpty) return;
      await tester.tap(more);
      await tester.pumpAndSettle();
    }

    await selectVariant(tester, 'Private label');
    await openOptions();
    expect(noteField(), 'Lunch');
    expect(page().qrPayload, receiveBitcoinAddresses.first);
    // The Payjoin request leaves the note out as well.
    await tester.tap(find.byType(BullSwitch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final request = Uri.parse(page().qrPayload).queryParameters;
    expect(request.containsKey('message'), isFalse);
    expect(request['pj'], 'https://payjoin.example.invalid/receive');
    await tester.tap(find.byType(BullSwitch));
    await tester.pumpAndSettle();
    // A new address keeps the note.
    await tester.ensureVisible(find.byTooltip('New address'));
    await tester.tap(find.byTooltip('New address'));
    await tester.pumpAndSettle();
    expect(page().addressText, receiveBitcoinAddresses.last);
    expect(noteField(), 'Lunch');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await selectVariant(tester, 'Note rejected');
    await openOptions();
    expect(noteField().length, 51);
    expect(find.text('Note must be 50 characters or fewer'), findsOneWidget);
    // The request keeps what was valid before: no note.
    expect(page().qrPayload, receiveBitcoinAddresses.first);
    await selectVariant(tester, 'First address');
    expect(find.text('Note must be 50 characters or fewer'), findsNothing);
  });

  testWidgets('a Liquid note stays out of the request, as the app', (
    tester,
  ) async {
    final entry = entryOf('receive-liquid');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    ReceiveQrPage page() =>
        tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage));
    await selectVariant(tester, 'Private label');
    expect(page().qrPayload, receiveLiquidAddresses.first);
    // A note the field rejects leaves the bare address, as before.
    await selectVariant(tester, 'Note rejected');
    expect(page().qrPayload, receiveLiquidAddresses.first);
    expect(find.text('Note must be 50 characters or fewer'), findsNothing);
    await tester.tap(find.text('MORE OPTIONS'));
    await tester.pumpAndSettle();
    expect(find.text('Note must be 50 characters or fewer'), findsOneWidget);
  });

  testWidgets('the Payjoin tile opens the Payjoin settings', (tester) async {
    final entry = entryOf('receive-bitcoin');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.text('MORE OPTIONS'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Payjoin'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-payjoin').path);
  });

  testWidgets('New address rotates the shown address and announces it', (
    tester,
  ) async {
    for (final (id, first, second) in [
      (
        'receive-bitcoin',
        receiveBitcoinAddresses.first,
        receiveBitcoinAddresses.last,
      ),
      (
        'receive-liquid',
        receiveLiquidAddresses.first,
        receiveLiquidAddresses.last,
      ),
    ]) {
      final entry = entryOf(id);
      await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
      String shown() =>
          tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage)).addressText;
      expect(shown(), first);
      await tester.tap(find.text('MORE OPTIONS'));
      await tester.pumpAndSettle();
      expect(find.text('Address #1'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('New address'));
      await tester.tap(find.byTooltip('New address'));
      await tester.pumpAndSettle();
      expect(shown(), second);
      expect(find.text('Address #2'), findsOneWidget);
      expect(find.text('New address'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await selectVariant(tester, 'First address');
      expect(shown(), first);
    }
  });

  testWidgets('high provider fee variant uses the same invoice warning gate', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning-qr');
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: const {'receive-lightning-qr': 'high-fees'},
        onSelected: (_, _) {},
        child: frameOf(entry.id)(entry),
      ),
    );
    expect(find.bySemanticsLabel('QR code'), findsNothing);
    expect(
      find.text('Total fee is 6.60% of the amount you are receiving'),
      findsOneWidget,
    );
    expect(
      find.text(
        'The swap provider charges 6.00% of the amount, more than usual.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('SHOW INVOICE ANYWAY'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('QR code'), findsOneWidget);
    expect(find.text('23,350 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets('direct Silent Payments receive has its wallet behind it', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final copied = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final id = 'tools-sp-receive';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-receive');
    final back = find.byTooltip('Close');
    expect(back, findsOneWidget);
    expect(
      tester.widget<SpReceivePage>(find.byType(SpReceivePage)).reusableAddress,
      spDemoReusableAddress,
    );
    final address = find.byWidgetPredicate(
      (widget) =>
          widget is BullValueLink && widget.value == spDemoReusableAddress,
    );
    await tester.ensureVisible(address);
    await tester.longPress(address);
    await tester.pumpAndSettle();
    expect(copied, [
      {'text': spDemoReusableAddress},
    ]);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(
      find.textContaining(RegExp('taproot', caseSensitive: false)),
    );
    await tester.pumpAndSettle();
    for (final (index, label) in [
      'Generate address',
      'Generate new address',
    ].indexed) {
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is BullButton && widget.label == label,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<SpReceivePage>(find.byType(SpReceivePage)).taprootAddress,
        spDemoTaprootAddresses[index],
      );
    }
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-wallet-detail');
    expect(find.byType(SpWalletDetailPage), findsOneWidget);
  });

  testWidgets(
    'Lightning creates the invoice directly and Edit returns to entry',
    (tester) async {
      final entry = entryOf('receive-lightning');
      await pumpFrame(tester, frameOf(entry.id)(entry));

      final create = find.text('CREATE INVOICE');
      expect(
        tester
            .widget<BullButton>(
              find.widgetWithText(BullButton, 'CREATE INVOICE'),
            )
            .disabled,
        isFalse,
      );
      await tester.tap(create);
      await tester.pumpAndSettle();
      expect(_location(tester), '/receive/lightning/qr');
      expect(find.byType(ReceiveQrPage), findsOneWidget);
      expect(create, findsNothing);

      await tester.tap(find.bySemanticsLabel(RegExp(r'^Edit amount')));
      await tester.pumpAndSettle();
      expect(_location(tester), '/receive/lightning');
      expect(find.byType(ReceiveAmountPage), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        '25,000',
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/wallet');
      expect(find.byType(WalletHomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the nested Lightning amount preview returns to the QR route', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning-amount');
    expect(entry.status, 'covered');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(find.byType(ReceiveAmountPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/lightning/qr');
    expect(find.byType(ReceiveQrPage), findsOneWidget);
  });

  testWidgets('the invoice keeps app copy, row order and QR geometry', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning-qr');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final qr = find.bySemanticsLabel('QR code');
    // The QR spans the content width.
    final qrSize = tester.getSize(qr);
    expect(qrSize.width, qrSize.height);
    expect(qrSize.width, greaterThan(300));
    // The amount is the hero; the rows under it end on what is received.
    // The unit of a boxed amount is drawn in the display face, in capitals.
    final labels = [
      '25,000 SATS',
      'Fees',
      'Message',
      'You receive',
      'Payments will be converted to Liquid L-BTC (not BTC). Learn more.',
    ];
    var previousBottom = tester.getBottomLeft(qr).dy;
    for (final label in labels) {
      final text = find.text(label, findRichText: true);
      expect(text, findsOneWidget);
      expect(tester.getTopLeft(text).dy, greaterThan(previousBottom));
      previousBottom = tester.getBottomLeft(text).dy;
    }
    await tester.tap(find.bySemanticsLabel('Fee details'));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveFeesSection), findsOneWidget);
    expect(
      find.text('This fee will be deducted from the amount sent'),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text('Swap fee (0.25%)')).dy,
      lessThan(tester.getTopLeft(find.text('Network fee')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Network fee')).dy,
      lessThan(tester.getTopLeft(find.text('Total fee')).dy),
    );
  });

  testWidgets('receive-bitcoin renders at its manifest path and routes back', (
    tester,
  ) async {
    final entry = entryOf('receive-bitcoin');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final page = find.byType(ReceiveQrPage);
    expect(page, findsOneWidget);
    expect(find.text('RECEIVE'), findsOneWidget);
    expect(find.text('MORE OPTIONS'), findsOneWidget);
    final qr = find.bySemanticsLabel('QR code');
    // The QR spans the content width; the address link sits under it.
    final address = find.bySemanticsLabel(RegExp('^Address: '));
    expect(address, findsOneWidget);
    expect(tester.getSize(qr), Size.square(tester.getSize(address).width));
    expect(
      tester.getBottomLeft(qr).dy,
      lessThan(tester.getTopLeft(address).dy),
    );
    expect(
      tester.getBottomLeft(address).dy,
      lessThan(tester.getTopLeft(find.text('MORE OPTIONS')).dy),
    );
    final router = GoRouter.of(tester.element(page));
    expect(router.routerDelegate.currentConfiguration.uri.path, entry.path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/wallet');
    expect(find.byType(WalletHomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Bitcoin Receive exposes the Payjoin request in the address sheet',
    (tester) async {
      final copied = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method != 'Clipboard.setData') return null;
        if (call.arguments case {'text': final String text}) {
          copied.add(text);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final entry = entryOf('receive-bitcoin');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      await tester.tap(find.text('MORE OPTIONS'));
      await tester.pumpAndSettle();
      expect(find.byType(ReceiveAdvancedSettingsSheet), findsOneWidget);
      expect(find.text('PRIVATE LABEL'), findsOneWidget);
      final group = find.byType(BullFieldGroup);
      expect(group, findsOneWidget);
      expect(
        find.descendant(
          of: group,
          matching: find.byType(ReceiveAmountRequestRow),
        ),
        findsOneWidget,
      );
      expect(find.text('Applies to all your receives'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Payjoin')).dy,
        lessThan(tester.getTopLeft(find.byTooltip('New address')).dy),
      );
      await tester.tap(find.byType(BullSwitch));
      await tester.pumpAndSettle();
      expect(find.text('Payjoin disclaimer'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final page = tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage));
      final request = Uri.parse(page.qrPayload);
      expect(request.scheme, 'bitcoin');
      expect(request.path, page.addressText);
      expect(
        request.queryParameters['pj'],
        'https://payjoin.example.invalid/receive',
      );

      // As in transaction details: a tap opens the address and its actions.
      Future<void> openAddressSheet() async {
        await tester.ensureVisible(find.bySemanticsLabel(RegExp('^Address: ')));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel(RegExp('^Address: ')));
        await tester.pumpAndSettle();
      }

      await openAddressSheet();
      expect(find.byType(ReceiveAddressSheet), findsOneWidget);
      expect(find.text('Copy address'), findsOneWidget);
      expect(find.text('Copy link'), findsNothing);
      // The Payjoin request is visible, not only the bare address.
      final shown = tester.widget<SelectableText>(
        find.descendant(
          of: find.byType(ReceiveAddressSheet),
          matching: find.byType(SelectableText),
        ),
      );
      expect(shown.data, page.qrPayload);
      await tester.tap(find.text('View in explorer'));
      await tester.pumpAndSettle();
      expect(find.byType(ReceiveAddressSheet), findsNothing);
      expect(copied, isEmpty);
      await openAddressSheet();
      // Copy takes the whole request: the note and Payjoin travel with it.
      await tester.tap(find.text('Copy address'));
      await tester.pumpAndSettle();
      expect(copied, [page.qrPayload]);
      // Copying closes the sheet and confirms it.
      expect(find.byType(ReceiveAddressSheet), findsNothing);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('Receive shares remembered Payjoin consent with Settings', (
    tester,
  ) async {
    final id = 'receive-bitcoin';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.tap(find.text('MORE OPTIONS'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BullSwitch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(ReceivePayjoinTile));
    await tester.pumpAndSettle();
    expect(find.byType(PayjoinSettingsPage), findsOneWidget);
    final receive = find
        .ancestor(of: find.text('Receive'), matching: find.byType(BullListRow))
        .first;
    final receiveSwitch = find.descendant(
      of: receive,
      matching: find.byType(BullSwitch),
    );
    expect(tester.widget<BullSwitch>(receiveSwitch).value, isTrue);
    await tester.tap(receiveSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<BullSwitch>(receiveSwitch).value, isFalse);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveAdvancedSettingsSheet), findsOneWidget);
    final receiveTileSwitch = find.byType(BullSwitch);
    expect(tester.widget<BullSwitch>(receiveTileSwitch).value, isFalse);
    // The remembered consent still holds: no disclaimer this time.
    await tester.tap(receiveTileSwitch);
    await tester.pumpAndSettle();
    expect(find.text('OK'), findsNothing);
    expect(tester.widget<BullSwitch>(receiveTileSwitch).value, isTrue);
  });

  testWidgets('on-chain QR opens and closes the request amount sheet', (
    tester,
  ) async {
    final id = 'receive-bitcoin';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final page = find.byType(ReceiveQrPage);
    expect(tester.widget<ReceiveQrPage>(page).qrPayload, isNotEmpty);
    // The amount is typed in "Request an amount" (prototype `r-options`),
    // opened from the row under "More options".
    await tester.tap(find.text('MORE OPTIONS'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ReceiveAmountRequestRow));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveAmountRequestSheet), findsOneWidget);
    expect(find.text('Request an amount'), findsOneWidget);
    await tester.tap(find.text('DONE'));
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveAmountRequestSheet), findsNothing);
  });
  testWidgets('swap reviews the fixture and returns to the original amount', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('move-swap')(entryOf('move-swap')));
    await tester.pumpAndSettle();
    final from = find.text('FROM');
    final to = find.text('TO');
    final amount = find.byType(SwapAmountField);
    final balance = find.text('Available balance');
    final feeMode = find.text('Subtract fees from amount');
    final advanced = find.byTooltip('Advanced Options');
    final proceed = find.widgetWithText(BullButton, 'CONTINUE');
    expect(find.text('Secure Bitcoin'), findsOneWidget);
    expect(find.text('Instant payments'), findsOneWidget);
    expect(find.text('340,000 sats'), findsWidgets);
    expect(find.textContaining('Swap limits:'), findsNothing);
    for (final (above, below) in [
      (advanced, from),
      (from, to),
      (to, amount),
      (amount, balance),
      (balance, feeMode),
      (feeMode, proceed),
    ]) {
      expect(
        tester.getTopLeft(above).dy,
        lessThan(tester.getTopLeft(below).dy),
      );
    }
    final footer = tester.getRect(proceed);
    expect(footer.left, 20);
    expect(footer.right, 370);
    expect(footer.bottom, 828);
    expect(footer.height, 54);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(find.text('Replace-by-fee activated'), findsOneWidget);
    expect(find.text('Select coins manually'), findsOneWidget);
    expect(find.textContaining('Network fee rate:'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(proceed);
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap/confirm');
    expect(find.text('+124,481'), findsOneWidget);
    expect(find.text('−125,400 SATS', findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap');
    expect(find.text('125,000'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('swap confirmation hands off to the real Status and Details', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-confirm')(entryOf('move-swap-confirm')),
    );
    await tester.pumpAndSettle();
    final fees = find.bySemanticsLabel('Fees: −919 sats');
    await tester.tap(fees);
    await tester.pumpAndSettle();
    final feeLabels = [
      'Network fee to swap',
      'Receive network fee',
      'Server network fees',
      'Swap fee (0.25%)',
      'Total fees',
      'Amount to send',
      'Total to send',
    ];
    for (var i = 1; i < feeLabels.length; i++) {
      expect(
        tester.getTopLeft(find.text(feeLabels[i - 1])).dy,
        lessThan(tester.getTopLeft(find.text(feeLabels[i])).dy),
      );
    }
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(BullButton, 'CONFIRM'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_location(tester), '/transaction/swap/demo-btc-liquid');
    final handOff = GoRouter.of(tester.element(find.byType(Scaffold).last))
        .routerDelegate
        .currentConfiguration
        .uri;
    expect(handOff.queryParameters['walletId'], 'btc');
    expect(handOff.queryParameters['returnHome'], 'true');
    expect(find.byType(TransactionPaymentStatus), findsOneWidget);
    final status = tester.widget<TransactionPaymentStatus>(
      find.byType(TransactionPaymentStatus),
    );
    expect(
      status.data.status,
      const TransactionPaymentText.word(.swapInProgress),
    );
    expect(status.data.progress.completed, 0);
    expect(status.data.progress.steps, [
      'Sending to swap',
      'Sent to swap',
      'Ready to claim',
      'Claim sent',
      'Confirmed',
    ]);
    await tester.tap(find.widgetWithText(BullButton, 'DETAILS'));
    await tester.pump();
    expect(find.byType(TransactionDetailsViewPage), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^Transfer details$', caseSensitive: false)),
      findsOneWidget,
    );
    expect(find.text('Swap status'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    await tester.tap(
      find
          .descendant(
            of: find.byType(TransactionDetailsViewPage),
            matching: find.byTooltip('Back'),
          )
          .hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('external transfer keeps the routed address editor in place', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('move-swap')(entryOf('move-swap')));
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();
    try {
      await tester.tap(find.bySemanticsLabel('External'));
    } finally {
      semantics.dispose();
    }
    await tester.pumpAndSettle();
    final address = find.byType(PaymentDestinationContent);
    expect(address, findsOneWidget);
    expect(find.text('Enter external wallet address'), findsOneWidget);
    expect(find.byTooltip('Reverse direction'), findsNothing);
    expect(
      tester.getTopLeft(find.byType(SwapWalletPairField<String>)).dy,
      lessThan(tester.getTopLeft(address).dy),
    );
    expect(
      tester.getBottomLeft(address).dy,
      lessThan(tester.getTopLeft(find.byType(SwapAmountField)).dy),
    );
    final field = find.descendant(
      of: address,
      matching: find.byType(EditableText),
    );
    Future<void> enterAddress(String text) async {
      await tester.enterText(field, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await enterAddress('not-an-address');
    expect(find.text('Enter or scan a valid Liquid address.'), findsOneWidget);
    expect(
      tester.widget<PaymentDestinationContent>(address).recognised,
      isFalse,
    );
    await enterAddress(swapDemoLiquidAddress);
    expect(find.text('Enter or scan a valid Liquid address.'), findsNothing);
    expect(find.text('Liquid address'), findsNothing);
    final recognized = tester.widget<PaymentDestinationContent>(address);
    expect(recognized.recognised, isTrue);
    expect(recognized.value, swapDemoLiquidAddress);
    await tester.tap(find.widgetWithText(BullButton, 'CONTINUE'));
    await tester.pumpAndSettle();
    final review = tester.widget<SwapConfirmPage>(find.byType(SwapConfirmPage));
    expect(review.external, isTrue);
    expect(
      find.textContaining('External Swap', findRichText: true),
      findsOneWidget,
    );
    expect(review.internalReview?.amountSats, 125521);
    expect(find.text('−125,521'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is BullValueLink && widget.value == swapDemoLiquidAddress,
      ),
      findsOneWidget,
    );
    expect(review.internalReview?.fees?.afterTotal.last, (
      kind: SwapFeeLineKind.receiveAmount,
      sats: 125000,
    ));
  });

  for (final (variant, recognized) in [
    ('external-valid', true),
    ('external-invalid', false),
  ]) {
    testWidgets('swap offers the $variant address directly in the viewer', (
      tester,
    ) async {
      final entry = entryOf('move-swap');
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {entry.id: variant},
          onSelected: (_, _) {},
          child: frameOf(entry.id)(entry),
        ),
      );
      await tester.pumpAndSettle();
      final editor = tester.widget<PaymentDestinationContent>(
        find.byType(PaymentDestinationContent),
      );
      expect(editor.kind, isNull);
      expect(
        editor.value,
        recognized ? swapDemoLiquidAddress : swapDemoInvalidAddress,
      );
      expect(
        editor.error,
        recognized ? null : 'Enter or scan a valid Liquid address.',
      );
      expect(editor.recognised, recognized);
      final pair = find.byType(BullTransferPairCard);
      expect(
        find.descendant(
          of: pair,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is BullValueLink &&
                widget.value == swapDemoLiquidAddress,
          ),
        ),
        recognized ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: pair, matching: find.text('TO')),
        findsOneWidget,
      );
      expect(find.text('To address'), findsNothing);
      expect(find.text('TO ADDRESS'), findsNothing);
      expect(
        find.descendant(of: pair, matching: find.byTooltip('Scan')),
        findsOneWidget,
      );
    });
  }

  testWidgets('external swap review opens the exact address from its To link', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channels = [
      MethodChannel('dev.fluttercommunity.plus/share'),
      MethodChannel('plugins.flutter.io/url_launcher'),
    ];
    final externalCalls = <MethodCall>[];
    for (final channel in channels) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        externalCalls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final copied = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final entry = entryOf('move-swap');
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: {entry.id: 'external-valid'},
        onSelected: (_, _) {},
        child: frameOf(entry.id)(entry),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(BullButton, 'CONTINUE'));
    await tester.pumpAndSettle();

    final semantics = tester.ensureSemantics();
    final link = find.bySemanticsLabel('To, $swapDemoLiquidAddress');
    try {
      expect(link, findsOneWidget);
      expect(
        tester.getSemantics(link),
        isSemantics(isButton: true, hasTapAction: true),
      );
      await tester.tap(link);
      await tester.pumpAndSettle();
    } finally {
      semantics.dispose();
    }
    final sheet = find.byType(BullValueSheet);
    expect(sheet, findsOneWidget);
    expect(tester.widget<BullValueSheet>(sheet).title, 'To');
    expect(find.text(swapDemoLiquidAddress), findsOneWidget);
    Finder action(String label) => find.descendant(
      of: sheet,
      matching: find.textContaining(RegExp('^$label\$', caseSensitive: false)),
    );
    await tester.tap(action('Share'));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    final destination = find.byWidgetPredicate(
      (widget) =>
          widget is BullValueLink && widget.value == swapDemoLiquidAddress,
    );
    await tester.tap(destination);
    await tester.pumpAndSettle();
    await tester.tap(action('View in explorer'));
    await tester.pumpAndSettle();
    expect(externalCalls, isEmpty);
    expect(sheet, findsNothing);
    await tester.tap(destination);
    await tester.pumpAndSettle();
    await tester.tap(action('Copy'));
    await tester.pumpAndSettle();
    expect(copied, [
      {'text': swapDemoLiquidAddress},
    ]);
    expect(find.text('Copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('external Bitcoin swap only recognizes its allowlisted fixture', (
    tester,
  ) async {
    final entry = entryOf('move-swap');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reverse direction'));
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();
    try {
      await tester.tap(find.bySemanticsLabel('External'));
    } finally {
      semantics.dispose();
    }
    await tester.pumpAndSettle();
    final address = find.byType(PaymentDestinationContent);
    final field = find.descendant(
      of: address,
      matching: find.byType(EditableText),
    );
    Future<void> enter(String value) async {
      await tester.enterText(field, value);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    await enter(
      '${swapDemoBitcoinAddress.substring(0, swapDemoBitcoinAddress.length - 1)}p',
    );
    final unlisted = tester.widget<PaymentDestinationContent>(address);
    expect(unlisted.recognised, isFalse);
    expect(unlisted.error, 'Enter or scan a valid Bitcoin address.');

    await enter(swapDemoBitcoinAddress);
    final listed = tester.widget<PaymentDestinationContent>(address);
    expect(listed.recognised, isTrue);
    expect(listed.kind, isNull);
    expect(listed.value, swapDemoBitcoinAddress);
    expect(listed.error, isNull);
    await tester.tap(find.widgetWithText(BullButton, 'CONTINUE'));
    await tester.pumpAndSettle();
    final review = tester.widget<SwapConfirmPage>(find.byType(SwapConfirmPage));
    expect(review.reviewDestination?.address, swapDemoBitcoinAddress);
  });

  testWidgets('wallet settings opens autoswap and Back pops it', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('settings-wallet')(entryOf('settings-wallet')),
    );
    await tester.tap(find.text('Swaps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto swap settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/autoswap-settings');
    expect(find.text('TARGET INSTANT WALLET BALANCE'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Show this amount in BTC').first);
    await tester.pumpAndSettle();
    final autoswap = tester.widget<AutoSwapSettingsPage>(
      find.byType(AutoSwapSettingsPage),
    );
    expect(autoswap.targetBalance.value, '0.0005');
    expect(autoswap.triggerBalance.value, '0.0015');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('move-swap-settings').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-wallet').path);
  });

  for (final (fixture, label, completed, failedAt) in [
    ('completed', TransactionPaymentText.word(.swapConfirmed), 4, null),
    ('failed', TransactionPaymentText.word(.swapFailed), 1, 1),
  ]) {
    testWidgets('swap Status preserves the $fixture terminal projection', (
      tester,
    ) async {
      final entry = entryOf('activity-swap');
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {entry.id: fixture},
          onSelected: (_, _) {},
          child: frameOf(entry.id)(entry),
        ),
      );
      final data = tester
          .widget<TransactionPaymentStatus>(
            find.byType(TransactionPaymentStatus),
          )
          .data;
      expect(data.status, label);
      expect(data.progress.completed, completed);
      expect(data.progress.failedAt, failedAt);
      expect(data.progress.steps.last, 'Confirmed');
    });
  }

  testWidgets('swap details do not launch system sharing or an explorer', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final shares = <MethodCall>[];
    const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      shares.add(call);
      return '';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(shareChannel, null));

    await pumpFrame(tester, frameOf('activity-swap')(entryOf('activity-swap')));
    await tester.tap(find.widgetWithText(BullButton, 'DETAILS'));
    await tester.pumpAndSettle();
    final txId = find.byWidgetPredicate(
      (widget) => widget is BullValueLink && widget.value == activitySampleTxId,
    );
    await tester.tap(txId);
    await tester.pumpAndSettle();
    final sheet = find.byType(BullSheetContent);
    expect(sheet, findsOneWidget);

    await tester.tap(
      find.textContaining(RegExp(r'^Share$', caseSensitive: false)),
    );
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    await tester.tap(txId);
    await tester.pumpAndSettle();
    await tester.tap(
      find.textContaining(RegExp(r'^View in explorer$', caseSensitive: false)),
    );
    await tester.pumpAndSettle();
    expect(shares, isEmpty);
    expect(sheet, findsNothing);
    expect(_location(tester), '/transaction/swap/atlas-completed-swap');
  });

  testWidgets('swap server uses the shared editor and tests only saved input', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-settings')(entryOf('move-swap-settings')),
    );
    expect(find.text('Auto Swap Settings'), findsNothing);
    expect(find.text('Swap Restore'), findsNothing);
    expect(find.text('Fallback swap provider'), findsNothing);
    final provider = find.text('Swap provider');
    final server = find.text('Swap server');
    expect(
      tester.getTopLeft(provider).dy,
      lessThan(tester.getTopLeft(server).dy),
    );
    await tester.ensureVisible(server);
    await tester.tap(server);
    await tester.pumpAndSettle();
    final editor = find.byType(SwapServerEditorContent);
    expect(editor, findsOneWidget);
    final test = find.text('TEST CONNECTION');
    await tester.ensureVisible(test);
    await tester.tap(test);
    await tester.pump();
    final progress = tester.widget<SwapServerTestContent>(
      find.byType(SwapServerTestContent),
    );
    expect(find.text('TESTING…'), findsOneWidget);
    expect(progress.testing, isTrue);
    expect(progress.onTest, isNull);
    expect(progress.outcome, isNull);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    expect(
      find.text('The swap server accepted the request. Swaps can use it.'),
      findsOneWidget,
    );
    final fields = find.descendant(
      of: editor,
      matching: find.byType(TextField),
    );
    expect(fields, findsNWidgets(3));
    Finder caption(String text) =>
        find.descendant(of: editor, matching: find.text(text));
    expect(
      tester.getTopLeft(caption('USERNAME')).dy,
      lessThan(tester.getTopLeft(caption('PASSWORD')).dy),
    );
    await tester.ensureVisible(fields.first);
    await tester.enterText(fields.first, 'other.example');
    await tester.pump();
    expect(find.text('Connected'), findsNothing);
    expect(
      tester
          .widget<SwapServerTestContent>(find.byType(SwapServerTestContent))
          .onTest,
      isNull,
    );
    final reset = find.text('RESET TO DEFAULT');
    await tester.ensureVisible(reset);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.byType(SwapServerEditorContent), findsNothing);
  });

  testWidgets('swap supports valid changed amounts and blocks while quoting', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('move-swap')(entryOf('move-swap')));
    await tester.pumpAndSettle();
    final amount = find.descendant(
      of: find.byType(SwapAmountField),
      matching: find.byType(EditableText),
    );
    final continueButton = find.widgetWithText(BullButton, 'CONTINUE');
    await tester.enterText(amount, '0');
    await tester.pump();
    expect(tester.widget<BullButton>(continueButton).disabled, isTrue);
    await tester.enterText(amount, '340001');
    await tester.pump();
    expect(tester.widget<BullButton>(continueButton).disabled, isTrue);
    expect(
      tester.widget<SwapAmountField>(find.byType(SwapAmountField)).error,
      isA<SwapAmountInsufficientFunds>(),
    );
    expect(find.text('Insufficient Funds'), findsOneWidget);
    await tester.enterText(amount, '24999');
    await tester.pump();
    expect(tester.widget<BullButton>(continueButton).disabled, isTrue);
    expect(
      tester.widget<SwapAmountField>(find.byType(SwapAmountField)).error,
      isA<SwapAmountBelowMinimum>().having(
        (error) => error.minSats,
        'minimum',
        25000,
      ),
    );
    expect(
      find.text('Amount is below minimum swap amount: 25000 sats'),
      findsOneWidget,
    );
    await tester.enterText(amount, '100000');
    await tester.pump();
    expect(tester.widget<BullButton>(continueButton).disabled, isFalse);
    await tester.tap(continueButton);
    await tester.pump();
    expect(tester.widget<SwapPage>(find.byType(SwapPage)).loading, isTrue);
    expect(tester.widget<BullButton>(continueButton).disabled, isTrue);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final review = tester.widget<SwapConfirmPage>(find.byType(SwapConfirmPage));
    expect(review.internalReview?.debitSats, 100400);
    expect(review.internalReview?.amountSats, 99544);
    await tester.tap(find.widgetWithText(BullButton, 'CONFIRM'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final status = tester.widget<TransactionPaymentStatus>(
      find.byType(TransactionPaymentStatus),
    );
    expect(status.data.amountSat, 99544);
    await tester.tap(find.widgetWithText(BullButton, 'DETAILS'));
    await tester.pumpAndSettle();
    final detailsPage = find.byType(TransactionDetailsViewPage);
    final details = tester.widget<TransactionDetailsViewPage>(detailsPage);
    final context = tester.element(detailsPage);
    final fees = details.rows.whereType<TransactionDetailsFeeRow>().single;
    expect(fees.estimate, isTrue);
    expect(fees.total.resolve(context), '−856 sats');
    expect(_feeLines(context, fees.afterTotal), [
      (label: 'Amount sent to swap', value: '−100,000 sats'),
    ]);
  });

  testWidgets('swap opens manual coin selection over advanced options', (
    tester,
  ) async {
    final entry = entryOf('move-swap');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Advanced Options'));
    await tester.pumpAndSettle();
    final options = find.byType(SwapAdvancedOptionsContent);
    final loc = SwapLocalizations.of(tester.element(options));
    await tester.tap(find.text(loc.sendSelectCoinsManually));
    await tester.pumpAndSettle();

    final picker = find.byType(CoinSelectionContent);
    expect(picker, findsOneWidget);
    final row = tester.widget<CoinSelectionContent>(picker).coins.single;
    await tester.tap(find.byKey(ValueKey(row.id)));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CoinSelectionContent>(picker).coins.single.selected,
      isTrue,
    );
    await tester.tap(
      find.descendant(
        of: picker,
        matching: find.byTooltip(loc.closeDialogButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(options, findsOneWidget);
  });

  testWidgets('swap reviews MAX after reversing and exact credit without RBF', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('move-swap')(entryOf('move-swap')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reverse direction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MAX'));
    await tester.pumpAndSettle();
    final page = tester.widget<SwapPage>(find.byType(SwapPage));
    expect(page.feeMode?.value, isFalse);
    expect(page.feeMode?.onChanged, isNull);
    await tester.tap(find.widgetWithText(BullButton, 'CONTINUE'));
    await tester.pumpAndSettle();
    final reviewPage = find.byType(SwapConfirmPage);
    final maxReview = tester.widget<SwapConfirmPage>(reviewPage);
    expect(maxReview.internalReview?.amountSats, 273301);
    expect(maxReview.internalReview?.fromWalletName, 'Instant payments');
    expect(maxReview.internalReview?.debitSats, 275000);
    expect(maxReview.internalReview?.destinationWalletName, 'Secure Bitcoin');
    expect(find.text('+273,301'), findsOneWidget);
    expect(find.text('From Instant payments'), findsOneWidget);
    expect(find.text('−275,000 SATS', findRichText: true), findsOneWidget);
    expect(find.text('Secure Bitcoin'), findsWidgets);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Reverse direction'));
    await tester.pumpAndSettle();
    final maxAfterReverse = tester.widget<SwapAmountField>(
      find.byType(SwapAmountField),
    );
    expect(maxAfterReverse.isMax, isTrue);
    expect(maxAfterReverse.inputText, '339600');
    final amount = find.descendant(
      of: find.byType(SwapAmountField),
      matching: find.byType(EditableText),
    );
    await tester.enterText(amount, '125000');
    await tester.pumpAndSettle();
    final semantics = tester.ensureSemantics();
    try {
      await tester.tap(find.bySemanticsLabel('Subtract fees from amount'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Advanced Options'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Replace-by-fee activated'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwapAdvancedOptionsContent>(
              find.byType(SwapAdvancedOptionsContent),
            )
            .rbfEnabled,
        isFalse,
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
    } finally {
      semantics.dispose();
    }
    await tester.tap(find.widgetWithText(BullButton, 'CONTINUE'));
    await tester.pumpAndSettle();
    final exactReview = tester.widget<SwapConfirmPage>(reviewPage);
    expect(exactReview.internalReview?.amountSats, 125000);
    expect(exactReview.internalReview?.debitSats, 125921);
    expect(find.text('+125,000'), findsOneWidget);
    expect(find.text('−125,921 SATS', findRichText: true), findsOneWidget);
    final extra = GoRouterState.of(tester.element(reviewPage)).extra;
    expect(
      extra,
      isA<SwapQuoteFixture>().having((quote) => quote.rbf, 'RBF', isFalse),
    );
  });

  testWidgets('swap exposes every supported currency with its precision', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('move-swap')(entryOf('move-swap')));
    await tester.pumpAndSettle();
    final input = tester.widget<SwapAmountField>(find.byType(SwapAmountField));
    // Read the domain enum rather than importing its native price-cache barrel.
    final source = File(
      '$atlasRepositoryRoot/packages/bull_pricer/lib/src/domain/entities/supported_currency.dart',
    );
    final registry = parseString(content: source.readAsStringSync())
        .unit
        .declarations
        .whereType<EnumDeclaration>()
        .single;
    expect(input.currencies.map((c) => (c.code, c.decimals)), [
      for (final currency in registry.body.constants)
        (
          (currency.arguments?.argumentList.arguments.first as StringLiteral)
              .stringValue,
          (currency.arguments?.argumentList.arguments.last as IntegerLiteral)
              .value,
        ),
    ]);
  });

  for (final (fixture, totalLabel, total, received, adjustment) in [
    ('pending', 'Estimated total fees', '−919 sats', null, null),
    ('funded', 'Total fees', '−919 sats', null, null),
    ('completed', 'Total fees', '−919 sats', '+124,481 sats', null),
    (
      'completed-adjusted',
      'Total fees',
      '−936 sats',
      '+124,464 sats',
      '−17 sats',
    ),
    ('failed', 'Estimated total fees', '−919 sats', null, null),
  ]) {
    testWidgets('swap details render the $fixture fee settlement', (
      tester,
    ) async {
      final entry = entryOf('activity-swap');
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {entry.id: fixture},
          onSelected: (_, _) {},
          child: frameOf(entry.id)(entry),
        ),
      );
      await tester.tap(find.widgetWithText(BullButton, 'DETAILS'));
      await tester.pumpAndSettle();
      final detailsPage = find.byType(TransactionDetailsViewPage);
      final page = tester.widget<TransactionDetailsViewPage>(detailsPage);
      final context = tester.element(detailsPage);
      final fee = page.rows.whereType<TransactionDetailsFeeRow>().single;
      expect(fee.estimate, totalLabel == 'Estimated total fees');
      expect(fee.total.resolve(context), total);
      expect(fee.total.resolveFiat(context), endsWith(' CAD'));
      expect(
        fee.fees.map((line) => line.amount.resolveFiat(context)),
        everyElement(endsWith(' CAD')),
      );
      expect(_feeLines(context, fee.fees), [
        (label: 'Network fee to swap', value: '−400 sats'),
        (label: 'Receive network fee', value: '−23 sats'),
        (label: 'Server network fees', value: '−178 sats'),
        (label: 'Swap fee (0.25%)', value: '−318 sats'),
        if (adjustment != null) (label: 'Fee change', value: adjustment),
      ]);
      expect(_feeLines(context, fee.afterTotal), [
        (label: 'Amount sent to swap', value: '−125,000 sats'),
        if (received != null) (label: 'Received', value: received),
      ]);
      final feeLink = find.bySemanticsLabel('Fees: $total');
      await tester.ensureVisible(feeLink);
      await tester.tap(feeLink);
      await tester.pumpAndSettle();
      expect(find.text(totalLabel), findsOneWidget);
      expect(find.text('Amount sent to swap'), findsOneWidget);
      expect(
        find.text('Received'),
        received == null ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('swap Details keeps the original Status animation mounted', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('activity-swap')(entryOf('activity-swap')));
    final status = find.byType(TransactionPaymentStatus, skipOffstage: false);
    final mounted = tester.element(status);
    await tester.tap(find.widgetWithText(BullButton, 'DETAILS'));
    await tester.pumpAndSettle();
    expect(tester.element(status), same(mounted));
    final button = find.widgetWithText(BullButton, 'STATUS');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(tester.element(status), same(mounted));
  });

  testWidgets('autoswap reports minimum and twice-target errors', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('move-autoswap')(entryOf('move-autoswap')));
    final fields = find.descendant(
      of: find.byType(AutoSwapSettingsPage),
      matching: find.byType(EditableText),
    );
    await tester.enterText(fields.at(0), '49999');
    await tester.pump();
    expect(
      find.text('Minimum balance threshold is 50000 sats'),
      findsOneWidget,
    );
    await tester.enterText(fields.at(0), '50000');
    await tester.enterText(fields.at(1), '99999');
    await tester.pump();
    expect(find.text('Minimum balance threshold is 50000 sats'), findsNothing);
    expect(
      find.text('Maximum balance must be at least 2x the target balance'),
      findsOneWidget,
    );
    await tester.enterText(fields.at(1), '100000');
    await tester.pump();
    expect(
      find.text('Maximum balance must be at least 2x the target balance'),
      findsNothing,
    );
  });

  testWidgets('autoswap strips non-digits from the maximum fee input', (
    tester,
  ) async {
    final entry = entryOf('move-autoswap');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final page = find.byType(AutoSwapSettingsPage);
    final field = find
        .descendant(of: page, matching: find.byType(EditableText))
        .at(2);
    await tester.enterText(field, 'a1.0%');
    await tester.pump();
    expect(tester.widget<AutoSwapSettingsPage>(page).maximumFee.value, '10');
    expect(tester.widget<EditableText>(field).controller.text, '10');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Maximum fee threshold is 10%'), findsNothing);
  });

  testWidgets('autoswap rejects a maximum fee above 10 percent after editing', (
    tester,
  ) async {
    final entry = entryOf('move-swap-settings');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.text('Auto swap settings'));
    await tester.pumpAndSettle();
    final page = find.byType(AutoSwapSettingsPage);
    final field = find
        .descendant(of: page, matching: find.byType(EditableText))
        .at(2);
    final error = find.text('Maximum fee threshold is 10%');
    await tester.enterText(field, '11');
    await tester.pump(const Duration(milliseconds: 499));
    expect(error, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(error, findsOneWidget);
    await tester.enterText(field, '10');
    await tester.pump();
    expect(error, findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    expect(error, findsNothing);
  });

  testWidgets('merged swaps settings hides only the editor when switched off', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-settings')(entryOf('move-swap-settings')),
    );
    final editor = find.text('Auto swap settings');
    expect(editor, findsOneWidget);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is BullSwitch && widget.semanticLabel == 'Auto swap',
      ),
    );
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(find.text('Recover a swap'), findsOneWidget);
    expect(find.text('Provider override'), findsNothing);
  });

  testWidgets('swap settings let every user choose the swap provider', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-settings')(entryOf('move-swap-settings')),
    );
    await tester.tap(find.text('Swap provider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trusted provider'));
    await tester.pumpAndSettle();
    expect(find.text('Trusted provider'), findsOneWidget);
    expect(find.text('Boltz'), findsNothing);
  });

  testWidgets('restore and rescue keep their nested settings stack', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('settings-wallet')(entryOf('settings-wallet')),
    );
    final recover = find.text('Recover a swap');
    await tester.tap(find.text('Swaps'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(recover);
    await tester.tap(recover);
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/swap-restore');
    await tester.tap(find.text('Cross-chain'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/swap-rescue');
    final retry = find.widgetWithText(BullButton, 'CHECK THE AMOUNT AGAIN');
    expect(retry.hitTestable(), findsOneWidget);
    expect(find.text('Amount could not be checked'), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('Amount is lower than expected'), findsOneWidget);
    final details = [
      'Created',
      'Transfer ID',
      'Type',
      'Transfer status',
      'Held for you',
      'You sent',
      'Route',
    ];
    for (var i = 1; i < details.length; i++) {
      expect(
        tester.getTopLeft(find.text(details[i - 1])).dy,
        lessThan(tester.getTopLeft(find.text(details[i])).dy),
      );
    }
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/swap-restore');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('move-swap-settings').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-wallet').path);
  });

  testWidgets('direct rescue entry backs through restore to swaps settings', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-rescue')(entryOf('move-swap-rescue')),
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/swap-restore');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap-settings');
  });

  const exchangeSettingsLinks = {
    'Maya Finch': 'exchange-account-info',
    'Preferences': 'exchange-app-settings',
    'Default Bitcoin wallets': 'exchange-default-wallets',
    'Referrals': 'exchange-referrals',
    'Security': 'exchange-security',
    'Statistics': 'exchange-statistics',
  };
  for (final MapEntry(key: label, value: id) in exchangeSettingsLinks.entries) {
    testWidgets('exchange settings opens $label and returns', (tester) async {
      final entry = entryOf('exchange-settings');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(id).path);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), entry.path);
    });
  }

  testWidgets('KYC previews loading, failure and the host-only slot', (
    tester,
  ) async {
    final entry = entryOf('exchange-kyc');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    final failure = find.text('Oops! Something went wrong');
    expect(failure, findsOneWidget);
    final progress = find.byType(BullFadingLinearProgress);
    await tester.tap(_button('Retry'));
    await tester.pump();
    expect(failure, findsNothing);
    expect(tester.widget<BullFadingLinearProgress>(progress).trigger, isTrue);

    await tester.tap(find.text('Loading'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Verification WebView').last);
    await tester.pumpAndSettle();
    expect(tester.widget<BullFadingLinearProgress>(progress).trigger, isFalse);
    expect(
      find.descendant(
        of: find.byType(ExchangeKycPage),
        matching: find.byType(Offstage, skipOffstage: false),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      GoRouter.of(tester.element(find.byType(ExchangeKycPage)))
          .routerDelegate
          .currentConfiguration
          .last
          .matchedLocation,
      entry.path,
    );
  });

  testWidgets('pay recipient details do not select the recipient', (
    tester,
  ) async {
    final entry = entryOf('exchange-pay');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final recipients = find.byType(ExchangePayRecipientsPage);
    final loc = ExchangeLocalizations.of(tester.element(recipients));
    final details = find.byTooltip(loc.recipientsShowDetails);

    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.text(loc.recipientsDetailTitle.toUpperCase()), findsOneWidget);
    expect(find.text('recipient@example.com'), findsOneWidget);
    expect(find.byType(ExchangeAmountPage), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(details, findsOneWidget);
    await tester.tap(details);
    await tester.pumpAndSettle();
    await tester.tap(_button(loc.recipientsContinue));
    await tester.pumpAndSettle();
    expect(find.byType(ExchangeAmountPage), findsOneWidget);
  });

  testWidgets('signed-in settings opens Recipients at Pay', (tester) async {
    final entry = entryOf('exchange-settings');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.ensureVisible(find.text('Recipients'));
    await tester.tap(find.text('Recipients'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('exchange-pay').path);
  });

  testWidgets('settings frame preserves the app row order and style', (
    tester,
  ) async {
    final entry = entryOf('exchange-settings');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final rows = find.byType(BullListRow);
    final titles = tester.widgetList<BullListRow>(rows).map((row) => row.title);
    expect(titles, [
      'Maya Finch',
      'Security',
      'Statistics',
      'Referrals',
      'Recipients',
      'Default Bitcoin wallets',
      'Transactions',
      'Preferences',
      'Secure file upload',
    ]);
    for (final label in ['Maya Finch', 'Secure file upload']) {
      final row = find.widgetWithText(BullListRow, label);
      await tester.ensureVisible(row);
      expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    }
  });

  for (final (id, copy) in [
    ('exchange-auth', 'Oops! Something went wrong'),
    ('exchange-kyc', 'Oops! Something went wrong'),
  ]) {
    testWidgets('$id frame preserves native failure chrome', (tester) async {
      final entry = entryOf(id);
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {id: 'failure'},
          onSelected: (_, _) {},
          child: frameOf(id)(entry),
        ),
      );
      // The shared failure panel: close, the failure in red, then Retry.
      final close = tester.getRect(find.byTooltip('Close'));
      final message = tester.getRect(find.text(copy));
      final retry = tester.getRect(_button('Retry'));
      expect(close.size, const Size.square(48));
      expect(message.top, greaterThan(close.bottom));
      expect(retry.top, greaterThan(message.bottom));
      expect(retry.height, greaterThanOrEqualTo(48));
      final context = tester.element(find.text(copy));
      expect(
        tester.widget<Text>(find.text(copy)).style?.color,
        context.bull.error,
      );
    });
  }

  testWidgets('exchange sign-out recovery stays in the simulated phone', (
    tester,
  ) async {
    final entry = entryOf('exchange-settings');
    await pumpFrame(tester, AtlasFramePane(entry: entry));
    await tester.tap(find.text('Signed in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign-out incomplete').last);
    await tester.pumpAndSettle();
    final toastAction = _button('Finish signing out');
    expect(toastAction, findsOneWidget);
    expect(
      find.descendant(of: find.byType(AtlasPhoneFrame), matching: toastAction),
      findsOneWidget,
    );
    expect(_location(tester), entry.path);
    expect(
      find.text(
        'Sign out is incomplete. Finish signing out before enabling exchange.',
      ),
      findsOneWidget,
    );
    expect(_button('Finish signing out'), findsOneWidget);
    final access = tester.widget<ExchangeSettingsPage>(
      find.byType(ExchangeSettingsPage),
    );
    expect(access.enabled, isFalse);
    expect(access.onChanged, isNull);
    await tester.tap(toastAction);
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    expect(toastAction, findsNothing);
    expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);
  });

  testWidgets('changing the access fixture replaces incomplete recovery', (
    tester,
  ) async {
    final entry = entryOf('exchange-access');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    await tester.tap(find.text('Signed out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign-out incomplete').last);
    await tester.pumpAndSettle();
    expect(_button('Finish signing out'), findsOneWidget);
    expect(find.text('Sign-out incomplete'), findsOneWidget);
    await tester.tap(find.text('Sign-out incomplete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Signed out').last);
    await tester.pumpAndSettle();
    expect(_button('Finish signing out'), findsNothing);
    expect(find.text('Exchange features'), findsOneWidget);
    expect(
      tester
          .widget<ExchangeSettingsPage>(find.byType(ExchangeSettingsPage))
          .enabled,
      isTrue,
    );
  });

  testWidgets(
    'signed-out settings offers direct sign-in without account rows',
    (tester) async {
      final entry = entryOf('exchange-settings');
      await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
      await tester.tap(find.text('Signed in'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Signed out').last);
      await tester.pumpAndSettle();
      expect(find.text('Account information'), findsNothing);
      final signIn = _button('Sign in or create an account');
      await tester.ensureVisible(signIn);
      await tester.pumpAndSettle();
      await tester.tap(signIn);
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf('exchange-auth').path);
    },
  );

  testWidgets('auth previews the native browsing state without a website', (
    tester,
  ) async {
    final entry = entryOf('exchange-auth');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    expect(find.text('Trading is unavailable.'), findsOneWidget);
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign-in WebView').last);
    await tester.pumpAndSettle();
    expect(find.text('Trading is unavailable.'), findsNothing);
    expect(
      tester.widget<ExchangeAuthPage>(find.byType(ExchangeAuthPage)).content,
      isA<Offstage>(),
    );
    expect(
      find.descendant(
        of: find.byType(ExchangeAuthPage),
        matching: find.byType(Offstage, skipOffstage: false),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isFalse,
    );
    expect(_location(tester), entry.path);
  });

  testWidgets('retrying unavailable exchange auth shows loading', (
    tester,
  ) async {
    final entry = entryOf('exchange-auth');
    await pumpFrame(tester, AtlasFramePane(entry: entry));
    final unavailable = find.text('Trading is unavailable.');
    expect(unavailable, findsOneWidget);
    await tester.tap(_button('Retry'));
    await tester.pump();
    expect(unavailable, findsNothing);
    final progress = find.byType(BullFadingLinearProgress);
    expect(tester.widget<BullFadingLinearProgress>(progress).trigger, isTrue);
  });

  testWidgets('retrying auth configuration failure shows loading', (
    tester,
  ) async {
    final entry = entryOf('exchange-auth');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Failure').last);
    await tester.pumpAndSettle();
    await tester.tap(_button('Retry'));
    await tester.pump();
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isTrue,
    );
  });

  testWidgets('auth previews the login failure dialog inside the phone', (
    tester,
  ) async {
    final entry = entryOf('exchange-auth');
    await pumpFrame(tester, AtlasFramePane(entry: entry));
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login failure dialog').last);
    await tester.pumpAndSettle();
    final dialog = find.descendant(
      of: find.byType(AtlasPhoneFrame),
      matching: find.byType(AlertDialog),
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Login Failed')),
      findsOneWidget,
    );
    await tester.tap(find.descendant(of: dialog, matching: find.text('OK')));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(
      tester.widget<ExchangeAuthPage>(find.byType(ExchangeAuthPage)).content,
      isA<Offstage>(),
    );
    expect(
      find.descendant(
        of: find.byType(ExchangeAuthPage),
        matching: find.byType(Offstage, skipOffstage: false),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isFalse,
    );
  });

  testWidgets('retry on login failure keeps the browsing content', (
    tester,
  ) async {
    final entry = entryOf('exchange-auth');
    await pumpFrame(tester, AtlasFramePane(entry: entry, fitWidth: true));
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login failure dialog').last);
    await tester.pumpAndSettle();
    final dialog = find.descendant(
      of: find.byType(AtlasPhoneFrame),
      matching: find.byType(AlertDialog),
    );
    await tester.tap(find.descendant(of: dialog, matching: find.text('RETRY')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ExchangeAuthPage),
        matching: find.byType(Offstage, skipOffstage: false),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<BullFadingLinearProgress>(
            find.byType(BullFadingLinearProgress),
          )
          .trigger,
      isFalse,
    );
  });

  testWidgets('website-only settings previews the deletion request notice', (
    tester,
  ) async {
    final entry = entryOf('exchange-settings');
    await pumpFrame(tester, AtlasFramePane(entry: entry));
    await tester.tap(find.text('Signed in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Website-only account').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete Account'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(BullButton, 'DELETE ACCOUNT'));
    await tester.pumpAndSettle();
    expect(find.text('Account Deletion Requested'), findsOneWidget);
    await tester.tap(find.widgetWithText(BullButton, 'CLOSE'));
    await tester.pumpAndSettle();
    expect(find.text('Account Deletion Requested'), findsNothing);
  });

  testWidgets('exchange dashboard opens the merged settings and returns', (
    tester,
  ) async {
    final dashboard = entryOf('exchange-dashboard');
    await pumpFrame(tester, frameOf(dashboard.id)(dashboard));
    final shortcuts = tester.widgetList<BullShortcut>(
      find.byType(BullShortcut),
    );
    expect(shortcuts.map((action) => action.label), [
      'Buy',
      'Sell',
      'Pay',
      'Activity',
    ]);
    expect(find.byType(ExchangeDashboardToggleTile), findsNWidgets(2));
    expect(find.byType(ExchangeLimitOrdersRow), findsOneWidget);
    await tester.tap(find.byTooltip('Exchange account'));
    await tester.pumpAndSettle();
    final settings = entryOf('exchange-account');
    expect(_location(tester), settings.path);
    expect(find.text('Maya Finch'), findsOneWidget);
    final toggle = find.byType(BullSwitch);
    expect(toggle, findsNothing);
    await tester.tap(_button('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Cancel'));
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
    await tester.tap(_button('Log out'));
    await tester.pumpAndSettle();
    expect(find.text('Log out of the Exchange?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(ExchangeDisableSheet),
        matching: _button('Log out'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<BullSwitch>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<BullSwitch>(toggle).value, isFalse);
    expect(_button('Sign in or create an account'), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings');
  });

  testWidgets('exchange dashboard links to limit order creation', (
    tester,
  ) async {
    final dashboard = entryOf('exchange-dashboard');
    final createOrder = entryOf('exchange-limit-create');
    await pumpFrame(tester, frameOf(dashboard.id)(dashboard));
    final button = find.text('Limit orders');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(_location(tester), createOrder.path);
    expect(find.byType(ExchangeLimitIntroPage), findsOneWidget);
  });

  for (final (id, variant, page) in [
    ('exchange-buy', 'review', ExchangeQuoteReviewPage),
    ('exchange-support-chat', 'thread', ExchangeSupportChatPage),
  ]) {
    testWidgets('$id mounts the selected $variant fixture', (tester) async {
      final entry = entryOf(id);
      await pumpFrame(
        tester,
        AtlasFixtureSelection(
          values: {id: variant},
          onSelected: (_, _) {},
          child: frameOf(id)(entry),
        ),
      );
      expect(
        AtlasFixtureVariants.options(id, variant)?.keys,
        contains(variant),
      );
      expect(find.byType(page), findsOneWidget);
    });
  }

  testWidgets('Exchange preview keeps unreadable distinct from signed out', (
    tester,
  ) async {
    final entry = entryOf('exchange-access');
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: {entry.id: 'unreadable'},
        onSelected: (_, _) {},
        child: frameOf(entry.id)(entry),
      ),
    );
    expect(
      find.text('Exchange access could not be read. Retry or reset it.'),
      findsOneWidget,
    );
    expect(
      tester.widget<BullSwitch>(find.byType(BullSwitch)).onChanged,
      isNull,
    );
    expect(_button('Sign in or create an account'), findsNothing);
  });

  testWidgets(
    'Exchange preview retains the switch state when its route rebuilds',
    (tester) async {
      final entry = entryOf('exchange-access');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      await tester.tap(find.byType(BullSwitch));
      await tester.pumpAndSettle();
      expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);

      final page = tester.element(find.byType(ExchangeSettingsPage));
      unawaited(
        GoRouter.of(page).replace<void>('${entry.path}?preview=updated'),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);
    },
  );

  testWidgets('exchange accelerate wait and Back return to the dashboard', (
    tester,
  ) async {
    final entry = entryOf('exchange-buy-accelerate');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(find.text('1,692 SATS', findRichText: true), findsOneWidget);
    final wait = _button('Wait for free withdrawal');
    await tester.tap(wait);
    await tester.pumpAndSettle();
    expect(_location(tester), '/exchange');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/exchange');
  });

  testWidgets('exchange landing links to auth which exits to wallet', (
    tester,
  ) async {
    final entry = entryOf('exchange-landing');
    await pumpFrame(tester, frameOf(entry.id)(entry));

    expect(_location(tester), entry.path);
    await tester.tap(find.text('SIGN IN'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('exchange-auth').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('home-wallet').path);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unavailable settings auth exits to wallet', (tester) async {
    final entry = entryOf('exchange-access');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(_button('Sign in or create an account'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('exchange-auth').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('home-wallet').path);
  });

  testWidgets('configuration failure in settings auth returns to access', (
    tester,
  ) async {
    final entry = entryOf('exchange-access');
    await pumpFrame(
      tester,
      AtlasFixtureSelection(
        values: const {'exchange-auth': 'failure'},
        onSelected: (_, _) {},
        child: frameOf(entry.id)(entry),
      ),
    );
    await tester.tap(_button('Sign in or create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Oops! Something went wrong'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
  });

  testWidgets('direct security returns through both settings pages', (
    tester,
  ) async {
    final entry = entryOf('exchange-security');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('exchange-settings').path);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('settings-hub').path);
  });

  testWidgets('exchange statistics shows the demo amounts and section names', (
    tester,
  ) async {
    final entry = entryOf('exchange-statistics');
    final semantics = tester.ensureSemantics();
    try {
      await pumpFrame(tester, frameOf(entry.id)(entry));
      expect(find.text('8,479.42'), findsOneWidget);
      expect(_money('108 trades · avg 134,067.00 CAD'), findsOneWidget);
      expect(
        find.bySemanticsLabel('108 trades · avg 134,067.00 CAD'),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsLabel('Sell'));
      await tester.pumpAndSettle();
      expect(find.text('150.00'), findsOneWidget);
      expect(find.text('8,479.42'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Total Trading Volume')),
        isSemantics(label: 'Total Trading Volume', isHeader: true),
      );
    } finally {
      semantics.dispose();
    }
  });
}

List<({String label, String value})> _feeLines(
  BuildContext context,
  List<TransactionDetailsFeeLine> rows,
) => [
  for (final row in rows)
    (label: row.label.resolve(context), value: row.amount.resolve(context)),
];

/// Supplies the atlas-only QR fixture even when Flutter bundles app assets.
class _AtlasFrameAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    const qrFixture = 'assets/import/QR-Placeholder.png';
    if (key != qrFixture) return rootBundle.load(key);
    final asset = File('$atlasRepositoryRoot/packages/atlas/$qrFixture');
    return ByteData.sublistView(asset.readAsBytesSync());
  }
}

/// The nested router's current location, read from the frame's page.
///
/// The frame is mounted inside the test's own `MaterialApp`, so the outermost
/// `Scaffold` has no router above it: the last mounted one is the page the
/// nested router is showing. `RouteMatchList.uri` only covers declarative
/// navigation, so a pushed page is read from its own match.
String _location(WidgetTester tester) {
  final scaffoldContext = tester.element(find.byType(Scaffold).last);
  final router =
      GoRouter.maybeOf(scaffoldContext) ??
      GoRouter.of(tester.element(find.byType(ExchangeKycPage)));
  return router.routerDelegate.currentConfiguration.last.matchedLocation;
}

/// Sends the nested router to a location the atlas has no frame for.
class _NavigatesAway extends StatefulWidget {
  const _NavigatesAway();

  @override
  State<_NavigatesAway> createState() => _NavigatesAwayState();
}

class _NavigatesAwayState extends State<_NavigatesAway> {
  @override
  void initState() {
    super.initState();
    // Not a manifest route, so this stays outside the framed set however many
    // flows gain a frame.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.go('/off-the-atlas'),
    );
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A [BullButton] by its label: uppercase buttons draw their text in capitals.
Finder _button(String label) => find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == label,
);
