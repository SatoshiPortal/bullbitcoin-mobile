import 'dart:io';

import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/pages.dart';
import 'package:receive_pages/receive_pages.dart'
    show ReceiveAmountPage, ReceiveQrPage;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_paths.dart';
import 'page_libraries.dart';

/// Maps every manifest entry in [atlasPageFrames] (118 ids) to the exact
/// shared page widget it must mount.
///
/// One line per manifest id. Shared frames (Ark, Activity details, Hardware
/// import, Signers, Network settings, Receive, Onboarding) still declare the
/// specific page type rendered for each id so a route cannot silently fall back
/// to an unrelated placeholder page.
const Map<String, Type> _expectedPages = {
  // Ark (shared ArkFrame, explicit per-id page)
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

  // Home & accounts
  'home-wallet': WalletHomePage,
  'accounts-wallet': WalletDetailPage,
  'accounts-coins': CoinsPage,
  'accounts-settings-wallet': WalletDetailsPage,
  'accounts-addresses': AddressesPage,

  // Start & onboarding
  'start-app-unlock': PinUnlockPage,
  'start-pin-settings': PinSettingsPage,
  'start-splash': OnboardingSplashPage,
  'start-onboarding': OnboardingSplashPage,
  'start-physical-recovery': OnboardingPhysicalRecoveryPage,
  'start-recover-options': OnboardingRecoverOptionsPage,

  // Backup
  'backup-options': BackupOptionsPage,
  'backup-settings': BackupSettingsPage,
  'backup-encrypted-vault': EncryptedVaultPage,
  'backup-data-backup': BackupMetadataIntroPage,
  'backup-recoverbull': RecoverBullSettingsPage,
  'backup-seed-viewer': SeedViewerPage,
  'backup-physical-test': PhysicalBackupPage,

  // Receive
  'receive-bitcoin': ReceiveQrPage,
  'receive-lightning': ReceiveAmountPage,
  'receive-lightning-qr': ReceiveQrPage,
  'receive-liquid': ReceiveQrPage,

  // Send
  'send-broadcast': BroadcastSignedTxPage,
  'send-broadcast-scan-nfc': BroadcastScanNfcPage,
  'send-broadcast-scan-qr': BroadcastScanQrPage,
  'send-consolidation': ConsolidationPage,
  'send-payment': SendPaymentPage,
  'send-replace-by-fee': ReplaceByFeePage,

  // Activity (shared ActivityTransactionDetailsFrame for detail variants)
  'activity-list': TransactionHistoryPage,
  'activity-exchange': TransactionHistoryPage,
  'activity-export': TransactionHistoryPage,
  'activity-pending': TransactionDetailsViewPage,
  'activity-transaction': TransactionDetailsViewPage,
  'activity-order': TransactionDetailsViewPage,
  'activity-order-swap': TransactionDetailsViewPage,
  'activity-payjoin': TransactionDetailsViewPage,
  'activity-payjoin-tx': TransactionDetailsViewPage,

  // Import (shared ImportHardwareFrame for hardware devices)
  'import-home': ImportHomePage,
  'import-hardware': ImportHardwareListPage,
  'import-mnemonic': ImportMnemonicPage,
  'import-script-type': ImportScriptTypePage,
  'import-watch-only': ImportWatchOnlyPage,
  'import-watch-only-scan': ScanWatchOnlyPage,
  'import-coldcard-mk4': ImportHardwarePage,
  'import-coldcard-q': ImportHardwarePage,
  'import-jade': ImportHardwarePage,
  'import-keystone': ImportHardwarePage,
  'import-krux': ImportHardwarePage,
  'import-passport': ImportHardwarePage,
  'import-seedsigner': ImportHardwarePage,
  'import-specter': ImportHardwarePage,

  // Settings
  'settings-hub': SettingsHubPage,
  'settings-about': SettingsListPage,
  'settings-danger-zone': SettingsListPage,
  'settings-app': SettingsListPage,
  'settings-wallet': SettingsListPage,
  'settings-electrum': NetworkSettingsPage,
  'settings-mempool': NetworkSettingsPage,
  'settings-service-status': NetworkSettingsPage,
  'settings-shortcuts': ShortcutsSettingsPage,
  'settings-exchange-shortcuts': ShortcutsSettingsPage,
  'settings-logs': LogSettingsPage,
  'settings-payjoin': PayjoinSettingsPage,
  'settings-payjoin-advanced': PayjoinAdvancedPage,
  'settings-permissions': PermissionsPage,
  'settings-search': SettingsSearchPage,
  'settings-tor': TorSettingsPage,

  // Silent Payments
  'tools-sp-coins': SpCoinsPage,
  'tools-sp-header-validation': SpHeaderValidationPage,
  'tools-sp-receive': SpReceivePage,
  'tools-sp-scan': SpScanPage,
  'tools-sp-settings': SpSettingsPage,
  'tools-sp-setup': SpSetupPage,
  'tools-sp-transaction': SpTransactionPage,
  'tools-sp-wallet-detail': SpWalletDetailPage,

  // Swaps & move
  'move-swap': SwapPage,
  'move-swap-confirm': SwapConfirmPage,
  'activity-swap': TransactionDetailsStatusSwitcher,
  'move-swap-settings': SwapsSettingsPage,
  'move-swap-rescue': SwapRescuePage,
  'move-swap-restore': SwapRestorePage,
  'move-autoswap': AutoSwapSettingsPage,

  // Exchange
  'exchange-buy-accelerate': ExchangeAcceleratePage,
  'exchange-access': ExchangeSettingsPage,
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

  // Tools
  'tools-bip85': Bip85Page,
  'tools-fee-source': FeeSourcePage,
  'tools-labels': LabelsPage,
  'tools-map': MerchantMapPage,
  'tools-views': ViewsPage,

  // Signers (shared BitBox/Ledger frames)
  'signers-bitbox-import': BitBoxActionPage,
  'signers-bitbox-sign': BitBoxActionPage,
  'signers-bitbox-verify': BitBoxActionPage,
  'signers-ledger-import': LedgerActionPage,
  'signers-ledger-sign': LedgerActionPage,
  'signers-ledger-verify': LedgerActionPage,
  'signers-show-psbt': ShowPsbtPage,
};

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

  Future<void> pumpFrame(WidgetTester tester, Widget frame) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: Scaffold(
          body: Directory.current.absolute.path == atlasRepositoryRoot
              ? DefaultAssetBundle(bundle: _AtlasMappingAssets(), child: frame)
              : frame,
        ),
      ),
    );
    await tester.pump();
  }

  test('every atlasPageFrames id maps to a publicly exported page', () {
    expect(
      _expectedPages.keys.toSet(),
      equals(atlasPageFrames.keys.toSet()),
      reason:
          'Keep _expectedPages in 1-to-1 sync with atlasPageFrames '
          '(${atlasPageFrames.length} entries).',
    );
    final exported = exportedPageClasses();
    expect(
      _expectedPages.values.map((type) => '$type').toSet().difference(exported),
      isEmpty,
      reason: 'Expected pages must be exported from an owner barrel or the legacy barrel.',
    );
  });

  for (final MapEntry(key: id, value: expectedPage) in _expectedPages.entries) {
    testWidgets('$id mounts $expectedPage', (tester) async {
      final build = atlasPageFrames[id];
      expect(build, isNotNull, reason: '$id is not in atlasPageFrames');
      if (build == null) return;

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

      expect(
        find.byType(expectedPage),
        findsOneWidget,
        reason: '$id must render the shared $expectedPage widget',
      );
      expect(tester.takeException(), isNull);
    });
  }
}

class _AtlasMappingAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final relative = key.startsWith('packages/bull_ui/')
        ? p.join(
            'packages',
            'bull_ui',
            p.joinAll(p.split(key.substring('packages/bull_ui/'.length))),
          )
        : key;
    final asset = File(p.join(atlasRepositoryRoot, relative));
    if (!asset.existsSync()) return rootBundle.load(key);
    return ByteData.sublistView(asset.readAsBytesSync());
  }
}
