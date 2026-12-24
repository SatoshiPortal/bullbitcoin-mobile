import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/pages/accounts_addresses_frame.dart';
import 'package:atlas/frames/pages/accounts_wallet_details_frame.dart';
import 'package:atlas/frames/pages/activity_exchange_frame.dart';
import 'package:atlas/frames/pages/activity_export_frame.dart';
import 'package:atlas/frames/pages/activity_pending_frame.dart';
import 'package:atlas/frames/pages/activity_transaction_details_frame.dart';
import 'package:atlas/frames/pages/ark_frame.dart';
import 'package:atlas/frames/pages/ark_receive_frame.dart';
import 'package:atlas/frames/pages/autoswap_settings_frame.dart';
import 'package:atlas/frames/pages/backup_data_frame.dart';
import 'package:atlas/frames/pages/backup_encrypted_vault_frame.dart';
import 'package:atlas/frames/pages/backup_options_frame.dart';
import 'package:atlas/frames/pages/backup_physical_test_frame.dart';
import 'package:atlas/frames/pages/backup_recoverbull_frame.dart';
import 'package:atlas/frames/pages/backup_seed_viewer_frame.dart';
import 'package:atlas/frames/pages/backup_settings_frame.dart';
import 'package:atlas/frames/pages/coins_frame.dart';
import 'package:atlas/frames/pages/exchange_accelerate_frame.dart';
import 'package:atlas/frames/pages/exchange_account_frame.dart';
import 'package:atlas/frames/pages/exchange_account_info_frame.dart';
import 'package:atlas/frames/pages/exchange_app_settings_frame.dart';
import 'package:atlas/frames/pages/exchange_auth_frame.dart';
import 'package:atlas/frames/pages/exchange_auto_buy_frame.dart';
import 'package:atlas/frames/pages/exchange_buy_frame.dart';
import 'package:atlas/frames/pages/exchange_dashboard_frame.dart';
import 'package:atlas/frames/pages/exchange_dca_frame.dart';
import 'package:atlas/frames/pages/exchange_default_wallets_frame.dart';
import 'package:atlas/frames/pages/exchange_fund_frame.dart';
import 'package:atlas/frames/pages/exchange_kyc_frame.dart';
import 'package:atlas/frames/pages/exchange_landing_frame.dart';
import 'package:atlas/frames/pages/exchange_limit_create_frame.dart';
import 'package:atlas/frames/pages/exchange_limit_details_frame.dart';
import 'package:atlas/frames/pages/exchange_pay_frame.dart';
import 'package:atlas/frames/pages/exchange_referrals_frame.dart';
import 'package:atlas/frames/pages/exchange_secure_upload_frame.dart';
import 'package:atlas/frames/pages/exchange_security_frame.dart';
import 'package:atlas/frames/pages/exchange_sell_frame.dart';
import 'package:atlas/frames/pages/exchange_settings_frame.dart';
import 'package:atlas/frames/pages/exchange_statistics_frame.dart';
import 'package:atlas/frames/pages/exchange_support_chat_frame.dart';
import 'package:atlas/frames/pages/exchange_withdraw_frame.dart';
import 'package:atlas/frames/pages/import_hardware_frame.dart';
import 'package:atlas/frames/pages/import_hardware_list_frame.dart';
import 'package:atlas/frames/pages/import_home_frame.dart';
import 'package:atlas/frames/pages/import_mnemonic_frame.dart';
import 'package:atlas/frames/pages/import_script_type_frame.dart';
import 'package:atlas/frames/pages/import_watch_only_frame.dart';
import 'package:atlas/frames/pages/onboarding_physical_recovery_frame.dart';
import 'package:atlas/frames/pages/onboarding_recover_options_frame.dart';
import 'package:atlas/frames/pages/onboarding_splash_frame.dart';
import 'package:atlas/frames/pages/onboarding_start_frame.dart';
import 'package:atlas/frames/pages/pin_settings_frame.dart';
import 'package:atlas/frames/pages/pin_unlock_frame.dart';
import 'package:atlas/frames/pages/receive_bitcoin_frame.dart';
import 'package:atlas/frames/pages/receive_lightning_amount_frame.dart';
import 'package:atlas/frames/pages/receive_lightning_frame.dart';
import 'package:atlas/frames/pages/receive_lightning_qr_frame.dart';
import 'package:atlas/frames/pages/receive_liquid_frame.dart';
import 'package:atlas/frames/pages/scan_watch_only_frame.dart';
import 'package:atlas/frames/pages/send_broadcast_frame.dart';
import 'package:atlas/frames/pages/send_broadcast_scan_nfc_frame.dart';
import 'package:atlas/frames/pages/send_broadcast_scan_qr_frame.dart';
import 'package:atlas/frames/pages/send_consolidation_frame.dart';
import 'package:atlas/frames/pages/send_payment_frame.dart';
import 'package:atlas/frames/pages/send_replace_by_fee_frame.dart';
import 'package:atlas/frames/pages/settings_app_frame.dart';
import 'package:atlas/frames/pages/settings_destination_frames.dart';
import 'package:atlas/frames/pages/settings_electrum_frame.dart';
import 'package:atlas/frames/pages/settings_exchange_shortcuts_frame.dart';
import 'package:atlas/frames/pages/settings_hub_frame.dart';
import 'package:atlas/frames/pages/settings_logs_frame.dart';
import 'package:atlas/frames/pages/settings_mempool_frame.dart';
import 'package:atlas/frames/pages/settings_payjoin_advanced_frame.dart';
import 'package:atlas/frames/pages/settings_payjoin_frame.dart';
import 'package:atlas/frames/pages/settings_permissions_frame.dart';
import 'package:atlas/frames/pages/settings_shortcuts_frame.dart';
import 'package:atlas/frames/pages/settings_search_frame.dart';
import 'package:atlas/frames/pages/settings_service_status_frame.dart';
import 'package:atlas/frames/pages/settings_tor_frame.dart';
import 'package:atlas/frames/pages/settings_wallet_frame.dart';
import 'package:atlas/frames/pages/signers_bitbox_frame.dart';
import 'package:atlas/frames/pages/signers_ledger_frame.dart';
import 'package:atlas/frames/pages/signers_show_psbt_frame.dart';
import 'package:atlas/frames/pages/sp_coins_frame.dart';
import 'package:atlas/frames/pages/sp_header_validation_frame.dart';
import 'package:atlas/frames/pages/sp_receive_frame.dart';
import 'package:atlas/frames/pages/sp_scan_frame.dart';
import 'package:atlas/frames/pages/sp_settings_frame.dart';
import 'package:atlas/frames/pages/sp_setup_frame.dart';
import 'package:atlas/frames/pages/sp_transaction_frame.dart';
import 'package:atlas/frames/pages/sp_wallet_detail_frame.dart';
import 'package:atlas/frames/pages/swap_confirm_frame.dart';
import 'package:atlas/frames/pages/swap_frame.dart';
import 'package:atlas/frames/pages/swap_rescue_frame.dart';
import 'package:atlas/frames/pages/swap_restore_frame.dart';
import 'package:atlas/frames/pages/swap_settings_frame.dart';
import 'package:atlas/frames/pages/swap_status_frame.dart';
import 'package:atlas/frames/pages/tools_bip85_frame.dart';
import 'package:atlas/frames/pages/tools_fee_source_frame.dart';
import 'package:atlas/frames/pages/tools_labels_frame.dart';
import 'package:atlas/frames/pages/tools_map_frame.dart';
import 'package:atlas/frames/pages/tools_views_frame.dart';
import 'package:atlas/frames/pages/transaction_history_frame.dart';
import 'package:atlas/frames/pages/wallet_detail_frame.dart';
import 'package:atlas/frames/pages/wallet_home_frame.dart';

/// The frames that come from `bull_ui` pages, keyed by manifest id.
///
/// A `bull_ui` page is presentational and web-compilable, so both tiers
/// attach the same builder: it renders on the desktop and in the browser, and
/// attaching it once is what keeps the two builds showing the same screen.
///
/// A page frame mounts its page with `AtlasNavigableFrame`, which supplies the
/// theme, the bull_ui localizations and a nested router at the entry's own
/// path — the three things the app provides and a bare widget does not. Only a
/// route entry (one with a `path`) can be framed here.
final Map<String, AtlasFrameBuilder> atlasPageFrames = {
  'ark-root': (entry) => ArkFrame(entry: entry),
  'ark-account': (entry) => ArkFrame(entry: entry),
  'ark-board': (entry) => ArkFrame(entry: entry),
  'ark-claim-recovery': (entry) => ArkFrame(entry: entry),
  'ark-exit-request': (entry) => ArkFrame(entry: entry),
  'ark-exits': (entry) => ArkFrame(entry: entry),
  'ark-info': (entry) => ArkFrame(entry: entry),
  'ark-pay': (entry) => ArkFrame(entry: entry),
  'ark-receive': (entry) => ArkReceiveFrame(entry: entry),
  'ark-review': (entry) => ArkFrame(entry: entry),
  'ark-unavailable': (entry) => ArkFrame(entry: entry),
  'ark-vtxos': (entry) => ArkFrame(entry: entry),
  'home-wallet': (entry) => WalletHomeFrame(entry: entry),
  'accounts-wallet': (entry) => WalletDetailFrame(entry: entry),
  'start-app-unlock': (entry) => PinUnlockFrame(entry: entry),
  'start-pin-settings': (entry) => PinSettingsFrame(entry: entry),
  'start-splash': (entry) => OnboardingSplashFrame(entry: entry),
  'settings-hub': (entry) => SettingsHubFrame(entry: entry),
  'backup-options': (entry) => BackupOptionsFrame(entry: entry),
  'receive-bitcoin': (entry) => ReceiveBitcoinFrame(entry: entry),
  'receive-lightning': (entry) => ReceiveLightningFrame(entry: entry),
  'receive-lightning-amount': (entry) =>
      ReceiveLightningAmountFrame(entry: entry),
  'receive-lightning-qr': (entry) => ReceiveLightningQrFrame(entry: entry),
  'receive-liquid': (entry) => ReceiveLiquidFrame(entry: entry),
  'send-broadcast': (entry) => SendBroadcastFrame(entry: entry),
  'send-broadcast-scan-nfc': (entry) => SendBroadcastScanNfcFrame(entry: entry),
  'send-broadcast-scan-qr': (entry) => SendBroadcastScanQrFrame(entry: entry),
  'send-consolidation': (entry) => SendConsolidationFrame(entry: entry),
  'send-payment': (entry) => SendPaymentFrame(entry: entry),
  'send-replace-by-fee': (entry) => SendReplaceByFeeFrame(entry: entry),
  'activity-list': (entry) => TransactionHistoryFrame(entry: entry),
  'activity-transaction': (entry) =>
      ActivityTransactionDetailsFrame(entry: entry),
  'activity-order': (entry) => ActivityTransactionDetailsFrame(entry: entry),
  'activity-order-swap': (entry) =>
      ActivityTransactionDetailsFrame(entry: entry),
  'activity-payjoin': (entry) => ActivityTransactionDetailsFrame(entry: entry),
  'activity-payjoin-tx': (entry) =>
      ActivityTransactionDetailsFrame(entry: entry),
  'accounts-coins': (entry) => CoinsFrame(entry: entry),
  'import-coldcard-mk4': (entry) => ImportHardwareFrame(entry: entry),
  'import-coldcard-q': (entry) => ImportHardwareFrame(entry: entry),
  'import-hardware': (entry) => ImportHardwareListFrame(entry: entry),
  'import-home': (entry) => ImportHomeFrame(entry: entry),
  'import-jade': (entry) => ImportHardwareFrame(entry: entry),
  'import-keystone': (entry) => ImportHardwareFrame(entry: entry),
  'import-krux': (entry) => ImportHardwareFrame(entry: entry),
  'import-mnemonic': (entry) => ImportMnemonicFrame(entry: entry),
  'import-passport': (entry) => ImportHardwareFrame(entry: entry),
  'import-script-type': (entry) => ImportScriptTypeFrame(entry: entry),
  'import-seedsigner': (entry) => ImportHardwareFrame(entry: entry),
  'import-specter': (entry) => ImportHardwareFrame(entry: entry),
  'import-watch-only': (entry) => ImportWatchOnlyFrame(entry: entry),
  'import-watch-only-scan': (entry) => ScanWatchOnlyFrame(entry: entry),
  'settings-app': (entry) => SettingsAppFrame(entry: entry),
  'settings-about': (entry) => SettingsAboutFrame(entry: entry),
  'settings-danger-zone': (entry) => SettingsDangerZoneFrame(entry: entry),
  'settings-electrum': (entry) => SettingsElectrumFrame(entry: entry),
  'settings-exchange-shortcuts': (entry) =>
      SettingsExchangeShortcutsFrame(entry: entry),
  'settings-logs': (entry) => SettingsLogsFrame(entry: entry),
  'settings-mempool': (entry) => SettingsMempoolFrame(entry: entry),
  'settings-payjoin-advanced': (entry) =>
      SettingsPayjoinAdvancedFrame(entry: entry),
  'settings-payjoin': (entry) => SettingsPayjoinFrame(entry: entry),
  'settings-permissions': (entry) => SettingsPermissionsFrame(entry: entry),
  'settings-shortcuts': (entry) => SettingsShortcutsFrame(entry: entry),
  'settings-search': (entry) => SettingsSearchFrame(entry: entry),
  'settings-service-status': (entry) =>
      SettingsServiceStatusFrame(entry: entry),
  'settings-tor': (entry) => SettingsTorFrame(entry: entry),
  'settings-wallet': (entry) => SettingsWalletFrame(
    entry: entry,
    network: SettingsWalletFrame.networkFromUri(Uri.base),
  ),
  'tools-sp-coins': (entry) => SpCoinsFrame(entry: entry),
  'tools-sp-header-validation': (entry) =>
      SpHeaderValidationFrame(entry: entry),
  'tools-sp-receive': (entry) => SpReceiveFrame(entry: entry),
  'tools-sp-scan': (entry) => SpScanFrame(entry: entry),
  'tools-sp-settings': (entry) => SpSettingsFrame(entry: entry),
  'tools-sp-setup': (entry) => SpSetupFrame(entry: entry),
  'tools-sp-transaction': (entry) => SpTransactionFrame(entry: entry),
  'tools-sp-wallet-detail': (entry) => SpWalletDetailFrame(entry: entry),
  'move-swap': (entry) => SwapFrame(entry: entry),
  'move-swap-confirm': (entry) => SwapConfirmFrame(entry: entry),
  'activity-swap': (entry) => SwapStatusFrame(entry: entry),
  'move-swap-settings': (entry) => SwapSettingsFrame(entry: entry),
  'move-swap-rescue': (entry) => SwapRescueFrame(entry: entry),
  'move-swap-restore': (entry) => SwapRestoreFrame(entry: entry),
  'move-autoswap': (entry) => AutoSwapSettingsFrame(entry: entry),
  'exchange-buy-accelerate': (entry) => ExchangeAccelerateFrame(entry: entry),
  'exchange-access': (entry) => ExchangeSettingsFrame(entry: entry),
  'exchange-account': (entry) => ExchangeAccountFrame(entry: entry),
  'exchange-account-info': (entry) => ExchangeAccountInfoFrame(entry: entry),
  'exchange-app-settings': (entry) => ExchangeAppSettingsFrame(entry: entry),
  'exchange-auth': (entry) => ExchangeAuthFrame(entry: entry),
  'exchange-auto-buy': (entry) => ExchangeAutoBuyFrame(entry: entry),
  'exchange-buy': (entry) => ExchangeBuyFrame(entry: entry),
  'exchange-dashboard': (entry) => ExchangeDashboardFrame(entry: entry),
  'exchange-dca': (entry) => ExchangeDcaFrame(entry: entry),
  'exchange-default-wallets': (entry) =>
      ExchangeDefaultWalletsFrame(entry: entry),
  'exchange-fund': (entry) => ExchangeFundFrame(entry: entry),
  'exchange-kyc': (entry) => ExchangeKycFrame(entry: entry),
  'exchange-landing': (entry) => ExchangeLandingFrame(entry: entry),
  'exchange-limit-create': (entry) => ExchangeLimitCreateFrame(entry: entry),
  'exchange-limit-details': (entry) => ExchangeLimitDetailsFrame(entry: entry),
  'exchange-pay': (entry) => ExchangePayFrame(entry: entry),
  'exchange-referrals': (entry) => ExchangeReferralsFrame(entry: entry),
  'exchange-secure-upload': (entry) => ExchangeSecureUploadFrame(entry: entry),
  'exchange-security': (entry) => ExchangeSecurityFrame(entry: entry),
  'exchange-sell': (entry) => ExchangeSellFrame(entry: entry),
  'exchange-settings': (entry) => ExchangeSettingsFrame(entry: entry),
  'exchange-statistics': (entry) => ExchangeStatisticsFrame(entry: entry),
  'exchange-support-chat': (entry) => ExchangeSupportChatFrame(entry: entry),
  'exchange-withdraw': (entry) => ExchangeWithdrawFrame(entry: entry),
  'backup-settings': (entry) => BackupSettingsFrame(entry: entry),
  'backup-encrypted-vault': (entry) => BackupEncryptedVaultFrame(entry: entry),
  'backup-data-backup': (entry) => BackupDataFrame(entry: entry),
  'backup-recoverbull': (entry) => BackupRecoverBullFrame(entry: entry),
  'backup-seed-viewer': (entry) => BackupSeedViewerFrame(entry: entry),
  'backup-physical-test': (entry) => BackupPhysicalTestFrame(entry: entry),
  'tools-bip85': (entry) => ToolsBip85Frame(entry: entry),
  'tools-fee-source': (entry) => ToolsFeeSourceFrame(entry: entry),
  'tools-labels': (entry) => ToolsLabelsFrame(entry: entry),
  'tools-map': (entry) => ToolsMapFrame(entry: entry),
  'tools-views': (entry) => ToolsViewsFrame(entry: entry),
  'start-onboarding': (entry) => OnboardingStartFrame(entry: entry),
  'start-physical-recovery': (entry) =>
      OnboardingPhysicalRecoveryFrame(entry: entry),
  'start-recover-options': (entry) =>
      OnboardingRecoverOptionsFrame(entry: entry),
  'accounts-settings-wallet': (entry) =>
      AccountsWalletDetailsFrame(entry: entry),
  'accounts-addresses': (entry) => AccountsAddressesFrame(entry: entry),
  'activity-exchange': (entry) => ActivityExchangeFrame(entry: entry),
  'activity-export': (entry) => ActivityExportFrame(entry: entry),
  'activity-pending': (entry) => ActivityPendingFrame(entry: entry),
  'signers-bitbox-import': (entry) => SignersBitBoxFrame(entry: entry),
  'signers-bitbox-sign': (entry) => SignersBitBoxFrame(entry: entry),
  'signers-bitbox-verify': (entry) => SignersBitBoxFrame(entry: entry),
  'signers-ledger-import': (entry) => SignersLedgerFrame(entry: entry),
  'signers-ledger-sign': (entry) => SignersLedgerFrame(entry: entry),
  'signers-ledger-verify': (entry) => SignersLedgerFrame(entry: entry),
  'signers-show-psbt': (entry) => SignersShowPsbtFrame(entry: entry),
};
