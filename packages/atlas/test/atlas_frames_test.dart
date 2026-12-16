import 'dart:io';

import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_desktop_only_frames.dart';
import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/atlas_frames.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:atlas/frames/pages/settings_wallet_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullConfirmDialog,
        BullFadingLinearProgress,
        BullPaymentViewSwitch,
        BullReceiveSendButtons,
        BullThemeX;
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../tool/atlas_paths.dart';

/// Keeps the framed entries attached to real routes of the manifest.
///
/// A frame is keyed by a manifest id, so a renamed id silently loses its frame
/// and an entry without a path cannot host a nested router at all. Both are
/// static mistakes; this test reports them before the viewer is opened.
void main() {
  setUpAll(() async {
    await (FontLoader(
      'Golos Text',
    )..addFont(rootBundle.load('assets/fonts/GolosText.ttf'))).load();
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

  Future<void> pumpFrame(WidgetTester tester, Widget frame) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: Scaffold(
          body: Directory.current.absolute.path == atlasRepositoryRoot
              ? DefaultAssetBundle(bundle: _AtlasFrameAssets(), child: frame)
              : frame,
        ),
      ),
    );
    await tester.pump();
  }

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
    'ark-pay': ArkPaymentPage,
    'ark-receive': ArkReceivePage,
    'ark-review': ArkOperationReviewPage,
    'ark-unavailable': ArkUnavailablePage,
    'ark-vtxos': ArkVtxosPage,
    'accounts-coins': CoinsPage,
    'accounts-wallet': WalletDetailPage,
    'activity-list': TransactionHistoryPage,
    'activity-pending': PendingTransactionPage,
    'activity-transaction': TransactionDetailsContent,
    'activity-order': TransactionDetailsContent,
    'activity-order-swap': TransactionDetailsContent,
    'activity-payjoin': TransactionDetailsContent,
    'activity-payjoin-tx': TransactionDetailsContent,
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
    'send-payment': PaymentReviewPage,
    'send-replace-by-fee': ReplaceByFeePage,
    'import-coldcard-mk4': ImportHardwarePage,
    'import-coldcard-q': ImportHardwarePage,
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
    'settings-electrum': NetworkSettingsPage,
    'settings-exchange-quick-actions': QuickActionsSettingsPage,
    'settings-logs': LogSettingsPage,
    'settings-mempool': NetworkSettingsPage,
    'settings-payjoin-advanced': PayjoinAdvancedPage,
    'settings-payjoin': PayjoinSettingsPage,
    'settings-permissions': PermissionsPage,
    'settings-quick-actions': QuickActionsSettingsPage,
    'settings-search': SettingsSearchPage,
    'settings-service-status': NetworkSettingsPage,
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
    'move-swap-settings': SwapSettingsPage,
    'move-swap-rescue': SwapRescuePage,
    'move-swap-restore': SwapRestorePage,
    'move-autoswap': AutoSwapSettingsPage,
    'exchange-buy-accelerate': ExchangeAcceleratePage,
    'exchange-access': ExchangeAccessPage,
    'exchange-account-info': ExchangeAccountInfoPage,
    'exchange-app-settings': ExchangeAppSettingsPage,
    'exchange-auth': ExchangeAuthPage,
    'exchange-dashboard': ExchangeDashboardPage,
    'exchange-default-wallets': ExchangeDefaultWalletsPage,
    'exchange-kyc': ExchangeKycPage,
    'exchange-landing': ExchangeLandingPage,
    'exchange-referrals': ExchangeReferralsPage,
    'exchange-security': ExchangeSecurityPage,
    'exchange-settings': ExchangeSettingsPage,
    'exchange-statistics': ExchangeStatisticsPage,
    'backup-settings': BackupSettingsPage,
    'backup-seed-viewer': SeedViewerPage,
    'backup-physical-test': PhysicalBackupPage,
    'tools-bip85': Bip85Page,
    'tools-fee-source': FeeSourcePage,
    'tools-labels': LabelsPage,
    'tools-map': MerchantMapPage,
    'tools-price-history': PriceHistoryPage,
    'tools-views': ViewsPage,
    'start-onboarding': OnboardingSplashPage,
    'start-physical-recovery': OnboardingPhysicalRecoveryPage,
    'start-recover-options': OnboardingRecoverOptionsPage,
    'accounts-settings-wallet': WalletDetailsPage,
    'accounts-addresses': AddressesPage,
    'activity-exchange': TransactionHistoryPage,
    'activity-export': ExportTransactionsPage,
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
    'backup-data-backup': '/settings/backup-settings/data-backup',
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
        expect(
          _location(tester),
          id == 'exchange-buy-accelerate'
              ? '/buy/demo-order-1/accelerate'
              : entryOf(id).path,
        );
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

  testWidgets('signer fixture states can be selected without connecting', (
    tester,
  ) async {
    const id = 'signers-bitbox-verify';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    expect(find.text('Connect Your BitBox Device'), findsOneWidget);
    final start = tester.widget<BullButton>(find.byType(BullButton).first);
    expect(start.label, 'Verify Address');
    expect(start.disabled, isTrue);

    await tester.tap(find.text('Initial'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pairing code'));
    await tester.pumpAndSettle();
    expect(find.text('DEMO 0000'), findsOneWidget);
    expect(_location(tester), '/bitbox-verify-address');

    await tester.tap(find.text('Pairing code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Address verification'));
    await tester.pumpAndSettle();
    expect(find.text('Address to verify:'), findsOneWidget);
    expect(_location(tester), '/bitbox-verify-address');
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

    await tester.tap(find.text('Receive'));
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
    'backup-settings': 'Money backup',
    'backup-seed-viewer': 'Show Seeds',
    'backup-physical-test': 'Store it somewhere safe.',
    'tools-bip85': 'Next HEX',
    'tools-fee-source': 'Mempool',
    'tools-labels': 'Import Labels',
    'tools-map': 'Search places',
    'tools-price-history': '130,500.00',
  };

  testWidgets(
    'a pending transaction switches to Status and back to its facts',
    (tester) async {
      final entry = entryOf('activity-pending');
      await pumpFrame(tester, frameOf(entry.id)(entry));
      expect(find.text('Secure Bitcoin'), findsOneWidget);

      await tester.tap(find.text('Status').last);
      await tester.pump();
      expect(find.byType(TransactionPaymentStatus), findsOneWidget);

      await tester.tap(find.text('Details'));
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

  const backupSettingsLinks = {
    'Start Backup': 'backup-options',
    'Test Backup': 'backup-options',
    'Recoverbull': 'backup-recoverbull',
    'Metadata backup': 'backup-data-backup',
    'Labels': 'tools-labels',
    'Transaction History': 'activity-export',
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
      await tester.tap(find.text('I Understand'));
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
    await tester.tap(find.text('Bitcoin fee source'));
    await tester.pumpAndSettle();
    expect(find.byType(FeeSourcePage), findsOneWidget);
    await tester.tap(find.text('Mempool'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FeeSourcePage>(find.byType(FeeSourcePage))
          .options
          .singleWhere((option) => option.selected)
          .label,
      'Mempool',
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
  });

  const spSettingsLinks = {
    'Open wallet': 'tools-sp-wallet-detail',
    'Coins': 'tools-sp-coins',
    'Scan': 'tools-sp-scan',
    'Header validation': 'tools-sp-header-validation',
  };
  for (final MapEntry(key: label, value: id) in spSettingsLinks.entries) {
    testWidgets('Silent Payments settings opens $label and returns', (
      tester,
    ) async {
      final settings = entryOf('tools-sp-settings');
      await pumpFrame(tester, frameOf(settings.id)(settings));
      final action = find.text(label);
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(id).path);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), settings.path);
    });
  }

  testWidgets(
    'Silent Payments wallet opens its scan, receive and send routes',
    (tester) async {
      final wallet = entryOf('tools-sp-wallet-detail');
      await pumpFrame(tester, frameOf(wallet.id)(wallet));
      await tester.tap(find.text('Scan behind'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-scan');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), wallet.path);

      await tester.tap(find.text('Receive'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-receive');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), wallet.path);

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/send');
    },
  );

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

      await tester.tap(find.text('Verifying'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-header-validation');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), wallet.path);

      await tester.tap(find.text('SP'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-transaction-details');
      await tester.tap(find.text('Verifying'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-header-validation');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), '/sp-transaction-details');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(_location(tester), wallet.path);
    },
  );

  testWidgets('Silent Payments setup chooses the real success destination', (
    tester,
  ) async {
    final setup = entryOf('tools-sp-setup');
    await pumpFrame(tester, frameOf(setup.id)(setup));
    await tester.ensureVisible(find.text('Create'));
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
    // The nested router owns the preview stack, not the app setup listener.
    GoRouter.of(tester.element(find.byType(WalletHomePage))).pop();
    await tester.pumpAndSettle();
    final existing = find.text('Import existing wallet');
    await tester.ensureVisible(existing);
    await tester.tap(existing);
    await tester.ensureVisible(find.text('Create'));
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/sp-scan');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), setup.path);
  });

  const importHomeLinks = {
    'Import Mnemonic': 'import-mnemonic',
    'Import watch-only': 'import-watch-only',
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

  for (final MapEntry(key: label, value: id) in importHomeLinks.entries) {
    testWidgets('import home links $label to $id', (tester) async {
      await pumpFrame(tester, frameOf('import-home')(entryOf('import-home')));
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
    await tester.tap(find.text('Import Mnemonic'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-mnemonic-home');

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/select-script-type');
    expect(find.text('Segwit'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-mnemonic-home');

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('home-wallet').path);
    expect(find.byType(WalletHomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('watch-only opens the scanner and closes back to import', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('import-home')(entryOf('import-home')));
    await tester.tap(find.text('Import watch-only'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan QR'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-watch-only-scanner');

    await tester.tap(find.byTooltip('Close'));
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
    await tester.tap(find.text('Open the camera'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-watch-only-scanner');

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/import-jade');
    expect(tester.takeException(), isNull);
  });

  testWidgets('wallet home follows linked routes and returns on back', (
    tester,
  ) async {
    final entry = entryOf('home-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/send');
    expect(find.byType(PaymentReviewPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');

    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/bitcoin');
    if (!atlasPageFrames.containsKey('receive-bitcoin')) {
      expect(find.text('Not framed by the atlas'), findsOneWidget);
    }
    final router = GoRouter.of(tester.element(find.byType(Scaffold).last));
    router.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bitcoin wallet'));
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

  testWidgets('selected wallet links to payments, addresses and home', (
    tester,
  ) async {
    final entry = entryOf('accounts-wallet');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    expect(entry.path, '/wallet/:walletId');
    expect(_location(tester), '/wallet/atlas-btc');
    expect(find.text('Bitcoin wallet'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/send');
    expect(find.byType(PaymentReviewPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet/atlas-btc');

    await tester.tap(find.byTooltip('Wallet settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-btc');
    expect(find.byType(WalletDetailsPage), findsOneWidget);
    await tester.tap(find.text('Addresses'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-btc/addresses');
    expect(find.byType(AddressesPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-btc');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet/atlas-btc');

    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/bitcoin');
    expect(find.byType(ReceiveQrPage), findsOneWidget);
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
    for (final (title, id, watchOnly) in [
      ('Liquid wallet', 'atlas-lbtc', false),
      ('Cold storage', 'atlas-cold', true),
    ]) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(_location(tester), '/wallet/$id');
      final detail = tester.widget<WalletDetailPage>(
        find.byType(WalletDetailPage),
      );
      expect(detail.wallet.name, title);
      expect(
        tester
            .widget<BullReceiveSendButtons>(find.byType(BullReceiveSendButtons))
            .onSend,
        watchOnly ? isNull : isNotNull,
      );
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('broadcast opens both scanner routes and returns on back', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(_location(tester), entry.path);
    expect(find.text('Paste a PSBT or transaction HEX'), findsOneWidget);

    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-broadcast-scan-qr').path);
    expect(find.byType(BroadcastScanQrPage), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);

    await tester.tap(find.text('PushTx'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-broadcast-scan-nfc').path);
    expect(find.byType(BroadcastScanNfcPage), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-payment').path);
    expect(find.byType(PaymentReviewPage), findsOneWidget);
  });

  testWidgets('NFC opens at its own path and goes back to broadcast', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast-scan-nfc');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(_location(tester), entry.path);
    expect(find.text('Waiting for an NFC tag'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-broadcast').path);
    await tester.tap(find.text('PushTx'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
  });

  testWidgets('QR opens at its own path and closes to broadcast', (
    tester,
  ) async {
    final entry = entryOf('send-broadcast-scan-qr');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(_location(tester), entry.path);
    expect(find.text('2 / 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('send-broadcast').path);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
  });

  testWidgets('consolidation uses a wallet path and returns to wallet home', (
    tester,
  ) async {
    final entry = entryOf('send-consolidation');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(entry.path, '/consolidate/:walletId');
    expect(_location(tester), '/consolidate/demo-liquid');
    expect(find.text('960 sats'), findsOneWidget);
    final submit = find.widgetWithText(BullButton, 'Consolidate');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Consolidation started'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('home-wallet').path);
    expect(find.byType(WalletHomePage), findsOneWidget);
  });

  testWidgets('fee replacement keeps broadcast inert and pops when linked', (
    tester,
  ) async {
    final entry = entryOf('send-replace-by-fee');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(_location(tester), entry.path);
    expect(find.text('Fee Rate: 2.0 sat/vbyte'), findsOneWidget);
    await tester.tap(find.text('Fastest'));
    await tester.pumpAndSettle();
    final broadcast = find.widgetWithText(BullButton, 'Broadcast');
    expect(tester.widget<BullButton>(broadcast).disabled, isTrue);
    await tester.tapAt(tester.getCenter(broadcast));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);

    // The completed transaction fixture has no fee replacement action.
    // Supply an entrance just for the nested router test.
    final caller = entryOf('activity-transaction');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpFrame(
      tester,
      AtlasNavigableFrame(
        entry: caller,
        initialPathParameters: const {
          'txId': '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        },
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => AtlasLink.open(context, entry.id),
            child: const Text('Open fee replacement'),
          ),
        ),
      ),
    );
    final callerPath = _location(tester);
    await tester.tap(find.text('Open fee replacement'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), callerPath);
  });

  testWidgets('send-payment frames the review at its manifest path', (
    tester,
  ) async {
    final entry = entryOf('send-payment');
    await pumpFrame(tester, frameOf(entry.id)(entry));

    expect(find.text('CONFIRM PAYMENT'), findsOneWidget);
    expect(find.text('−251,240 sats'), findsOneWidget);
    final router = GoRouter.of(tester.element(find.byType(PaymentReviewPage)));
    expect(router.routerDelegate.currentConfiguration.uri.path, entry.path);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Payjoin fallback switches between details and payment status', (
    tester,
  ) async {
    final entry = entryOf('activity-payjoin');
    final semantics = tester.ensureSemantics();
    try {
      await pumpFrame(tester, frameOf(entry.id)(entry));
      expect(find.text('Aborted'), findsOneWidget);

      Finder tab(String label) => find.descendant(
        of: find.byType(BullPaymentViewSwitch),
        matching: find.text(label),
      );
      await tester.tap(tab('Status'));
      await tester.pump();
      expect(find.byType(TransactionPaymentStatus), findsOneWidget);
      expect(find.text('WITHOUT PAYJOIN'), findsOneWidget);
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(
        tester.getSize(find.byTooltip('Close')).shortestSide,
        greaterThanOrEqualTo(48),
      );

      await tester.tap(tab('Details'));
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
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/transactions',
    );

    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is TransactionHistoryRow &&
            widget.key == const ValueKey('sample-pending'),
      ),
    );
    await tester.pumpAndSettle();
    expect(_location(tester), '/transaction/sample-pending');
    expect(find.text('Pending in the mempool'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Receive'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sample-pending')), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(TransactionHistoryRow),
        matching: find.text('2 hours ago'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/transaction/sample-receive',
    );
    expect(find.byType(TransactionDetailsContent), findsOneWidget);
    expect(find.text('Amount received'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transactions');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/wallet');
  });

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

  testWidgets('coins opens the funding transaction and returns to wallet', (
    tester,
  ) async {
    final entry = entryOf('accounts-coins');
    expect(entry.status, 'covered');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.pumpAndSettle();
    expect(_location(tester), '/coins');
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('12 confs'), findsOneWidget);

    await tester.tap(find.text('Savings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transaction/sample-savings');
    expect(find.byType(TransactionDetailsContent), findsOneWidget);
    expect(find.text('Savings'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/coins');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
    expect(find.byType(WalletHomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Security PIN opens from App and Back returns to App', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));

    expect(find.text('Security PIN'), findsNothing);
    await tester.tap(find.text('App'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Security PIN'));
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
    expect(find.text('Words'), findsOneWidget);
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
    await tester.scrollUntilVisible(find.text('Addresses'), 200);
    await tester.tap(find.text('Addresses'));
    await tester.pumpAndSettle();
    expect(
      _location(tester),
      '/settings/wallet-details/atlas-savings/addresses',
    );

    expect(find.text('bc1q-demo-receive-0'), findsOneWidget);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('bc1q-demo-change-0'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/wallet-details/atlas-savings');
  });

  testWidgets('exchange history filters orders and returns from export', (
    tester,
  ) async {
    final entry = entryOf('activity-exchange');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    Finder order(String type) => find.byWidgetPredicate(
      (widget) =>
          widget is TransactionHistoryRow &&
          widget.key == ValueKey('exchange-$type'),
    );
    final sell = order('Sell');
    final buy = order('Buy');
    expect(sell, findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Buy'));
    await tester.pumpAndSettle();
    expect(sell, findsNothing);
    expect(buy, findsOneWidget);
    await tester.tap(buy);
    await tester.pumpAndSettle();
    expect(_location(tester), '/transactions/exchange');

    await tester.tap(find.byTooltip('Export CSV'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transactions/export');
    await tester.tap(find.text('Start date'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Any'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transactions/exchange');
    expect(sell, findsNothing);
  });

  testWidgets('a PIN of four digits unlocks into the wallet home', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('start-app-unlock')(entryOf('start-app-unlock')),
    );

    // The pad scrambles on every tap, so each digit is found by its own label.
    for (final digit in ['1', '2', '3', '4']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.tap(find.text('Unlock'));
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
      'Terms of Service',
      'Service Status',
      'Logs',
      'Source code',
    ]);
    expect(hub.entries[1].icon, Icons.backup_outlined);
    expect(hub.entries[5].icon, Icons.monitor_heart);
    expect(hub.entries.last.leading, isA<SettingsSourceCodeIcon>());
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
    await tester.tap(find.text('App version: 27.01.0'));
    expect(clipboard.single.arguments, {'text': '27.01.0'});

    await tester.tap(find.text('Service Status'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/service-status');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Search settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/search');
    expect(tester.takeException(), isNull);
  });

  for (final (hubRow, parent, row, destination) in [
    ('App', 'settings-app', 'Permissions', 'settings-permissions'),
    ('App', 'settings-app', 'Tor Settings', 'settings-tor'),
    ('App', 'settings-app', 'Quick Actions', 'settings-quick-actions'),
    ('Wallet', 'settings-wallet', 'Electrum Server', 'settings-electrum'),
    ('Wallet', 'settings-wallet', 'Mempool Server', 'settings-mempool'),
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
      await tester.tap(find.byTooltip('Back'));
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
            matching: find.byType(MergeSemantics),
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
      'Default Servers',
      ['fulcrum.bullbitcoin.com:50002', 'wes.bullbitcoin.com:50002'],
      'les.bullbitcoin.com:995',
    ),
    (
      'settings-mempool',
      'Default Server',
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
            .map((tile) => tile.server.title),
        hosts,
      );
      expect(tester.getRect(tile).left, 16);
      expect(tester.getSize(tile).width, 358);
      expect(
        tester.getBottomLeft(find.text(heading)).dy + 8,
        tester.getTopLeft(tile).dy,
      );
      expect(tester.getRect(button).left, 16);
      expect(tester.getSize(button).width, 358);
      await tester.tap(find.text('Liquid'));
      await tester.pumpAndSettle();
      expect(tester.widget<NetworkServerTile>(tiles).server.title, liquid);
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
      'Internet connection',
      'Bitcoin Electrum',
      'Liquid Electrum',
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

  testWidgets('price history atlas uses app price text and foreground', (
    tester,
  ) async {
    const id = 'tools-price-history';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final price = find.text('130,500.00');
    expect(
      tester.widget<Text>(price).style?.color,
      tester.element(price).bull.text,
    );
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
    expect(find.byType(LogsFilterContent), findsOneWidget);
    expect(find.text('Filter by Date'), findsOneWidget);
    await tester.tap(find.text('WARNING'));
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
    // Closing the sheet flushes the pending query, like the app.
    await tester.binding.handlePopRoute();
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
      find.descendant(of: confirm, matching: find.text('Delete')),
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
    final mempool = find.text('Live fee rates from your Mempool server.');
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
        expect(find.byType(NetworkServerSheetHeader), findsOneWidget);
        await tester.enterText(find.byType(TextFormField), host);
        await tester.tap(find.text('Add Server'));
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
        true,
        true,
        false,
        false,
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
            .map((tile) => tile.server.title)
            .skip(2),
        ['electrum-two.example:50002', 'electrum-one.example:50002'],
      );
      await tester.tap(find.byTooltip('Delete').first);
      await tester.pumpAndSettle();
      expect(find.text('Delete Custom Server'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tiles, findsNWidgets(4));
      await tester.tap(find.byTooltip('Delete').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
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
      (widget) => widget is NetworkServerTile && widget.server.title == host,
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
      await tester.tap(find.text('Add Server'));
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

  testWidgets('quick actions fixture uses the app editor face and empty slot', (
    tester,
  ) async {
    const id = 'settings-quick-actions';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final semantics = tester.ensureSemantics();
    try {
      final faces = find.byType(QuickActionsEditorFace);
      List<String> actionLabels() => tester
          .widgetList<QuickActionsEditorFace>(faces)
          .map((face) => face.label)
          .toList();
      final defaults = actionLabels();
      expect(defaults, [
        'History',
        'Swap',
        'Support',
        'More',
        'Pay',
        'Exchange',
        'Hide',
        'Price',
        'Map',
      ]);
      final history = tester.getSemantics(find.bySemanticsLabel('History'));
      final move = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Move to More'),
      );
      final moveDown = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Move down'),
      );
      expect(
        history.getSemanticsData().customSemanticsActionIds,
        containsAll([move, moveDown]),
      );
      history.owner?.performAction(
        history.id,
        SemanticsAction.customAction,
        move,
      );
      await tester.pumpAndSettle();
      expect(find.byType(QuickActionsEditorEmptySlot), findsOneWidget);
      final customized = actionLabels();
      expect(customized, isNot(defaults));
      await tester.tap(find.text('Restore defaults'));
      await tester.pump();
      expect(find.byType(BullConfirmDialog), findsNothing);
      expect(find.byType(QuickActionsEditorEmptySlot), findsNothing);
      expect(actionLabels(), defaults);
      await tester.pumpAndSettle();
      expect(find.text('Default actions restored.'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.byType(QuickActionsEditorEmptySlot), findsOneWidget);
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
        .map((tile) => tile.server.title);
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    await tester.tap(find.bySemanticsLabel('Add Custom Server'));
    await tester.pumpAndSettle();
    expect(find.byType(NetworkServerIntroduction), findsOneWidget);
    final url = find.byType(NetworkServerUrlField);
    final ssl = find.byType(NetworkServerEncryptionOption);
    final help = find.byType(NetworkServerHelp);
    expect(tester.getTopLeft(ssl).dy - tester.getBottomLeft(url).dy, 8);
    expect(tester.getTopLeft(help).dy - tester.getBottomLeft(ssl).dy, 8);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter a server URL'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'not-a-domain');
    await tester.tap(find.text('Save'));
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
    expect(find.text('(Auto-detected)'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Not Used'), findsOneWidget);
    expect(serverTitles(), ['mempool.bullbitcoin.com', 'mempool.example']);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Custom Server?'), findsOneWidget);
    await tester.tap(find.text('Delete'));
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
      final add = find.text('Add Server');
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.text("This field can't be empty"), findsOneWidget);
      await tester.enterText(field, 'ssl://node.example:50002');
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(
        find.text('Do not include protocol (ssl:// or tcp://).'),
        findsOneWidget,
      );
      await tester.enterText(field, 'node.example');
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
      expect(tester.widgetList<TextFormField>(field), hasLength(3));
      await tester.enterText(field.at(1), '0');
      await tester.pumpAndSettle();
      expect(find.text('Timeout must be positive'), findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(find.text('5'), findsNWidgets(2));
      await tester.enterText(field.at(1), '15');
      await tester.tap(find.text('Confirm'));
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
        'Enter amounts in',
        'Quick Actions',
        'Security PIN',
        'Tor Settings',
        'Dark Mode',
        'Screen Privacy',
        'Payment animations',
        'Permissions',
      ],
    ),
    (
      'settings-wallet',
      [
        'Payjoin',
        'Auto Swap',
        'Swaps',
        'Swap Restore',
        'Import Wallet',
        'Electrum Server',
        'Mempool Server',
        'Bitcoin fee source',
        'Broadcast Transaction',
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
        lessThan(
          tester.getTopLeft(find.byType(BackgroundPermissionsSection)).dy,
        ),
      );
      final toggle = find.descendant(of: row, matching: find.byType(Switch));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Error Reporting Program'), findsOneWidget);
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      expect(find.text('Restart required'), findsOneWidget);
      await tester.tap(find.text('Close the app'));
      await tester.pumpAndSettle();
      expect(tester.widget<PermissionConsentRow>(row).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Restart required'), findsOneWidget);
      await tester.tap(find.text('Close the app'));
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
    await tester.tap(find.bySemanticsLabel('Search settings'));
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

  testWidgets('Settings search folds accents and ranks titles above keywords', (
    tester,
  ) async {
    const id = 'settings-search';
    await pumpFrame(tester, frameOf(id)(entryOf(id)));
    final page = tester.widget<SettingsSearchPage>(
      find.byType(SettingsSearchPage),
    );
    expect(page.search('sécurity').map((result) => result.title), [
      'Security PIN',
    ]);
    expect(page.search('mempool').map((result) => result.title), [
      'Mempool Server',
      'Bitcoin fee source',
    ]);
    final input = find.byKey(const Key('settings-search-field'));
    await tester.enterText(input, 'sécurity');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Security PIN'));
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
        'Permissions',
        'Share usage statistics',
        'Send error reports',
        'Background Tasks',
        'Notifications',
        'Open system settings',
      ],
    ),
    (
      'settings-tor',
      [
        'Tor Settings',
        'CONNECTION',
        'Tor is ready',
        'Active transport: Direct',
        'SETTINGS',
        'External proxy (Orbot)',
        'Advanced',
        'Connection method · Automatic',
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
    await tester.tap(find.text('Advanced'));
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
    expect(find.text('Connection method · Snowflake'), findsOneWidget);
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
    expect(find.text('Advanced'), findsNothing);
  });

  testWidgets('wallet settings opens Ark and Back restores wallet settings', (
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
    for (final label in ['Auto Swap', 'Mempool Server', 'Bitcoin fee source']) {
      expect(find.text(label), findsNothing);
    }
    final link = find.text('Ark');
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byType(ArkSettingsPage), findsOneWidget);
    expect(_location(tester), entryOf('ark-root').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf(source).path);
  });

  for (final (id, findControl, targetId, targetPage) in [
    (
      'receive-lightning',
      () => find.text('Create invoice'),
      'receive-lightning-amount',
      ReceiveAmountPage,
    ),
    (
      'receive-lightning-amount',
      () => find.text('Create invoice'),
      'receive-lightning-qr',
      ReceiveQrPage,
    ),
    (
      'receive-lightning-qr',
      () => find.bySemanticsLabel('Edit amount'),
      'receive-lightning-amount',
      ReceiveAmountPage,
    ),
    (
      'receive-liquid',
      () => find.text('Lightning'),
      'receive-lightning',
      ReceiveAmountPage,
    ),
  ]) {
    testWidgets('$id follows its in-phone link and returns on Back', (
      tester,
    ) async {
      final entry = entryOf(id);
      await pumpFrame(tester, frameOf(id)(entry));
      await tester.pumpAndSettle();
      expect(_location(tester), entry.path);
      // The kit's top bar renders titles in caps and keeps the original
      // casing in semantics.
      expect(find.text('RECEIVE'), findsOneWidget);

      final control = findControl();
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(_location(tester), entryOf(targetId).path);
      expect(find.byType(targetPage), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(_location(tester), entry.path);
      expect(control, findsOneWidget);
      if (id == 'receive-liquid') {
        final liquid = tester.getSemantics(find.bySemanticsLabel('Liquid'));
        expect(
          liquid.getSemanticsData().flagsCollection.isSelected.toBoolOrNull(),
          isTrue,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Lightning walkthrough keeps both amount steps on Back', (
    tester,
  ) async {
    final entry = entryOf('receive-lightning');
    await pumpFrame(tester, frameOf(entry.id)(entry));

    final create = find.text('Create invoice');
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/lightning/amount');
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/lightning/qr');
    expect(find.text('Invoice'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Edit amount'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/lightning/amount');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/receive/lightning');
    expect(create, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('receive-bitcoin renders at its manifest path and routes back', (
    tester,
  ) async {
    final entry = entryOf('receive-bitcoin');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final page = find.byType(ReceiveQrPage);
    expect(page, findsOneWidget);
    expect(find.text('RECEIVE'), findsOneWidget);
    expect(find.text('Advanced settings'), findsOneWidget);
    final router = GoRouter.of(tester.element(page));
    expect(router.routerDelegate.currentConfiguration.uri.path, entry.path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(router.routerDelegate.currentConfiguration.uri.path, '/wallet');
    expect(find.byType(WalletHomePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('swap reviews the fixture and returns to the original amount', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('move-swap')(entryOf('move-swap')));
    expect(find.text('Swap limits: 25,000–250,000 sats'), findsOneWidget);
    await tester.tap(find.widgetWithText(BullButton, 'Continue'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap/confirm');
    expect(find.text('+124,481'), findsOneWidget);
    expect(find.text('−125,400 sats'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap');
    expect(find.text('125000'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('swap confirmation links to the transaction placeholder', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-confirm')(entryOf('move-swap-confirm')),
    );
    await tester.tap(find.widgetWithText(BullButton, 'CONFIRM'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/transaction/swap/demo-btc-liquid');
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap/confirm');
  });

  testWidgets('swap settings opens autoswap in the phone and Back pops it', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-settings')(entryOf('move-swap-settings')),
    );
    await tester.tap(find.text('Auto Swap Settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/autoswap-settings');
    expect(find.text('Target Instant Wallet Balance'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap-settings');
  });

  testWidgets('restore and rescue keep their nested settings stack', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('move-swap-settings')(entryOf('move-swap-settings')),
    );
    await tester.tap(find.text('Swap Restore'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/swap-restore');
    await tester.tap(find.text('Cross Chain'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/swap-rescue');
    final retry = find.widgetWithText(BullButton, 'CHECK THE AMOUNT AGAIN');
    expect(retry.hitTestable(), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('Amount is lower than expected'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/swap-restore');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/swap-settings');
  });

  testWidgets('direct rescue entry backs through restore to swap settings', (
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
    'Account Information': 'exchange-account-info',
    'App Settings': 'exchange-app-settings',
    'Default Bitcoin Wallets': 'exchange-default-wallets',
    'Referrals': 'exchange-referrals',
    'Security Settings': 'exchange-security',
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
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final failure = find.text('Could not load verification. Tap to retry.');
    expect(failure, findsOneWidget);
    await tester.tap(failure);
    await tester.pump();
    expect(failure, findsNothing);
    final progress = find.byType(BullFadingLinearProgress);
    expect(tester.widget<BullFadingLinearProgress>(progress).trigger, isTrue);

    await tester.tap(find.text('Loading'));
    // Indeterminate progress keeps scheduling frames while the menu opens.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Host webview slot').last);
    await tester.pumpAndSettle();
    expect(tester.widget<BullFadingLinearProgress>(progress).trigger, isFalse);
    expect(
      find.text('Host webview slot: external page not rendered'),
      findsOneWidget,
    );
    expect(_location(tester), entry.path);
  });

  testWidgets('exchange dashboard reaches auth through settings and access', (
    tester,
  ) async {
    final dashboard = entryOf('exchange-dashboard');
    await pumpFrame(tester, frameOf(dashboard.id)(dashboard));
    expect(find.byType(ExchangeDashboardToggleTile), findsNWidgets(2));
    expect(find.byType(ExchangeLimitOrdersCard), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings');
    await tester.tap(find.text('Exchange'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/exchange-access');
    await tester.tap(find.text('Sign in or create an account'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/exchange/auth');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/exchange-access');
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
    expect(find.text('Not framed by the atlas'), findsOneWidget);
  });

  testWidgets('signed-in Exchange settings offers to finish signing out', (
    tester,
  ) async {
    final entry = entryOf('exchange-settings');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    final logout = find.text('Log Out');
    await tester.ensureVisible(logout);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(find.text('Confirm Logout'), findsOneWidget);
    await tester.tap(find.text('Logout'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    expect(find.text("Sign out didn't finish on this device."), findsOneWidget);
    await tester.tap(find.text('Finish signing out'));
    await tester.pumpAndSettle();
    // The Exchange fixture owns the access variant; its PR covers the
    // incomplete state separately. This is the shared navigation contract.
    expect(_location(tester), entryOf('exchange-access').path);
    expect(find.byType(ExchangeAccessPage), findsOneWidget);
  });

  testWidgets('exchange accelerate wait and Back return to the dashboard', (
    tester,
  ) async {
    final entry = entryOf('exchange-buy-accelerate');
    await pumpFrame(tester, frameOf(entry.id)(entry));
    expect(find.text('1,250 sats'), findsOneWidget);
    final wait = find.widgetWithText(BullButton, 'Wait for free withdrawal');
    await tester.tap(wait);
    await tester.pumpAndSettle();
    expect(_location(tester), '/exchange');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpFrame(tester, frameOf(entry.id)(entry));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/exchange');
  });

  testWidgets('exchange landing links to auth and returns on Back', (
    tester,
  ) async {
    final entry = entryOf('exchange-landing');
    await pumpFrame(tester, frameOf(entry.id)(entry));

    expect(_location(tester), entry.path);
    await tester.tap(find.text('Login Or Sign up'));
    await tester.pumpAndSettle();
    expect(_location(tester), entryOf('exchange-auth').path);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), entry.path);
    expect(tester.takeException(), isNull);
  });

  testWidgets('exchange statistics shows the demo amounts and section names', (
    tester,
  ) async {
    final entry = entryOf('exchange-statistics');
    final semantics = tester.ensureSemantics();
    try {
      await pumpFrame(tester, frameOf(entry.id)(entry));
      expect(find.text('450.00 CAD'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Order Statistics')),
        isSemantics(label: 'Order Statistics', isHeader: true),
      );
    } finally {
      semantics.dispose();
    }
  });
}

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
String _location(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).last))
        .routerDelegate
        .currentConfiguration
        .last
        .matchedLocation;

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
