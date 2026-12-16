import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_paths.dart';

/// Infrastructure files inside `lib/frames/pages/` that host the nested router
/// or the page-frame registry rather than a screen fixture.
const Set<String> _excludedInfrastructureFiles = {
  'atlas_navigable_frame.dart',
  'atlas_pages.dart',
};

/// Base classes that indicate a private visual widget or painter defined inside
/// an atlas page frame.
const Set<String> _forbiddenPrivateSuperclasses = {
  'CustomPainter',
  'StatefulWidget',
  'StatelessWidget',
};

/// Flutter layout and drawing widgets that belong in `package:bull_ui/pages.dart`
/// rather than in an atlas page frame.
///
/// A thin page frame only instantiates its `bull_ui` page with deterministic
/// fixture data and callbacks; composing scaffolds, boxes, text, icons, images,
/// lists or custom painters in Atlas lets the catalog drift from the app.
const Set<String> _forbiddenDirectWidgets = {
  'Align',
  'Center',
  'Column',
  'Container',
  'CustomPaint',
  'DecoratedBox',
  'Expanded',
  'Flexible',
  'Icon',
  'Image',
  'ListView',
  'Padding',
  'Positioned',
  'Row',
  'Scaffold',
  'SelectableText',
  'SingleChildScrollView',
  'SizedBox',
  'Stack',
  'Text',
  'Wrap',
};

/// Static helper calls on forbidden widget classes (such as `Scaffold.of` or
/// `Scaffold.maybeOf`) that are lookups rather than widget instantiations.
const Set<String> _ignoredStaticLookups = {'maybeOf', 'of'};

/// Named arguments that carry no presentation, so the app need not pass them.
///
/// `key` names a widget for the fixture's own test and for element identity; it
/// says nothing about what the screen shows. Requiring the app to pass it would
/// make every fixture key an atlas-only usage, so it is excluded from the
/// `atlas-only-usage` argument check.
const Set<String> _ignoredUsageArguments = {'key'};

/// The syntactic rules a page frame must satisfy.
///
/// - `private-visual-class`: no private widget or painter defined in Atlas.
/// - `direct-layout-widget`: no Flutter layout/drawing widget composed by hand.
/// - `bull-composition`: no `Bull*` component instantiated by a frame. A frame
///   mounts its `bull_ui` page and that page composes the kit; a component the
///   frame wires itself is presentation the app does not share.
/// - `atlas-only-usage`: every bull_ui class, constructor and named argument a
///   frame uses must already be used by the app ([_ignoredUsageArguments] such
///   as `key` excepted). This is the rule that catches fake parity: a widget or
///   a parameter whose only caller is Atlas exists so the catalog can show a
///   screen the app never ships.
typedef _Violation = (String file, String symbol, String rule);

/// Existing frame debt in `packages/atlas/lib/frames/pages/`.
///
/// This baseline may only shrink:
/// - Adding a new private visual widget, direct layout/drawing widget, `Bull*`
///   composition or atlas-only bull_ui constructor/argument fails the test.
/// - Removing an existing violation also fails until its entry is deleted from
///   this set.
const Set<_Violation> _allowedViolations = {
  ('accounts_addresses_frame.dart', 'BullText', 'bull-composition'),
  ('accounts_addresses_frame.dart', 'Align', 'direct-layout-widget'),
  (
    'accounts_addresses_frame.dart',
    '_AddressesFixture',
    'private-visual-class',
  ),
  ('accounts_wallet_details_frame.dart', 'BullButton', 'bull-composition'),
  ('activity_exchange_frame.dart', 'BullText', 'bull-composition'),
  ('activity_exchange_frame.dart', '_ExchangeFixture', 'private-visual-class'),
  ('activity_export_frame.dart', '_ExportFixture', 'private-visual-class'),
  ('activity_pending_frame.dart', 'PendingTransactionData', 'atlas-only-usage'),
  ('activity_pending_frame.dart', 'PendingTransactionPage', 'atlas-only-usage'),
  ('activity_pending_frame.dart', 'BullAmount', 'bull-composition'),
  ('activity_pending_frame.dart', 'BullDetailsTable', 'bull-composition'),
  ('activity_pending_frame.dart', 'BullDetailsTableItem', 'bull-composition'),
  ('activity_pending_frame.dart', 'BullPaymentProgress', 'bull-composition'),
  ('activity_pending_frame.dart', 'BullPaymentViewSwitch', 'bull-composition'),
  ('activity_pending_frame.dart', 'BullPaymentViews', 'bull-composition'),
  ('activity_pending_frame.dart', 'BullText', 'bull-composition'),
  ('activity_pending_frame.dart', '_PendingFixture', 'private-visual-class'),
  (
    'activity_transaction_details_frame.dart',
    'TransactionDetailsContent',
    'atlas-only-usage',
  ),
  (
    'activity_transaction_details_frame.dart',
    'TransactionDetailsPage',
    'atlas-only-usage',
  ),
  ('activity_transaction_details_frame.dart', 'BullAmount', 'bull-composition'),
  (
    'activity_transaction_details_frame.dart',
    'BullPaymentProgress',
    'bull-composition',
  ),
  (
    'activity_transaction_details_frame.dart',
    'BullPaymentViewSwitch',
    'bull-composition',
  ),
  ('activity_transaction_details_frame.dart', 'BullText', 'bull-composition'),
  (
    'activity_transaction_details_frame.dart',
    '_TransactionFixture',
    'private-visual-class',
  ),
  ('ark_frame.dart', 'ArkExitDetailData', 'atlas-only-usage'),
  ('ark_frame.dart', 'BullAmountHero', 'bull-composition'),
  ('ark_frame.dart', 'BullAmountInput', 'bull-composition'),
  ('ark_frame.dart', 'BullBottomSheet', 'bull-composition'),
  ('ark_frame.dart', 'BullCopyValue', 'bull-composition'),
  ('ark_frame.dart', 'BullDetailsTable', 'bull-composition'),
  ('ark_frame.dart', 'BullDetailsTableItem', 'bull-composition'),
  ('ark_frame.dart', 'BullFeeLine', 'bull-composition'),
  ('ark_frame.dart', 'BullFeeSheet', 'bull-composition'),
  ('ark_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('ark_frame.dart', 'BullText', 'bull-composition'),
  ('ark_frame.dart', 'BullTextLink', 'bull-composition'),
  ('ark_frame.dart', '_ArkFixture', 'private-visual-class'),
  (
    'autoswap_settings_frame.dart',
    'AutoSwapSettingsPage.onBack',
    'atlas-only-usage',
  ),
  ('autoswap_settings_frame.dart', 'BullDropdown', 'bull-composition'),
  ('autoswap_settings_frame.dart', 'BullInputText', 'bull-composition'),
  ('autoswap_settings_frame.dart', 'BullPickerItem', 'bull-composition'),
  ('autoswap_settings_frame.dart', 'BullText', 'bull-composition'),
  ('autoswap_settings_frame.dart', 'Column', 'direct-layout-widget'),
  (
    'autoswap_settings_frame.dart',
    '_AutoSwapSettingsFixture',
    'private-visual-class',
  ),
  ('backup_physical_test_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('backup_physical_test_frame.dart', 'Text', 'direct-layout-widget'),
  ('backup_recoverbull_frame.dart', 'BullText', 'bull-composition'),
  ('backup_recoverbull_frame.dart', '_SettingsFixture', 'private-visual-class'),
  (
    'backup_seed_viewer_frame.dart',
    'SeedViewerPage.onBack',
    'atlas-only-usage',
  ),
  ('backup_seed_viewer_frame.dart', 'BullConfirmDialog', 'bull-composition'),
  ('backup_settings_frame.dart', 'BullSettingsEntryItem', 'bull-composition'),
  ('coins_frame.dart', 'CoinsPage.onOpenCoin', 'atlas-only-usage'),
  ('coins_frame.dart', 'BullDialog', 'bull-composition'),
  ('coins_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('coins_frame.dart', '_CoinsFixture', 'private-visual-class'),
  ('exchange_app_settings_frame.dart', 'BullPickerItem', 'bull-composition'),
  ('exchange_dashboard_frame.dart', 'BullQuickAction', 'bull-composition'),
  ('exchange_dashboard_frame.dart', 'BullQuickActionBar', 'bull-composition'),
  ('exchange_dashboard_frame.dart', 'Scaffold', 'direct-layout-widget'),
  ('exchange_dashboard_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'BullButton', 'bull-composition'),
  (
    'exchange_default_wallets_frame.dart',
    'BullPaymentDestinationInput',
    'bull-composition',
  ),
  ('exchange_default_wallets_frame.dart', 'BullText', 'bull-composition'),
  ('exchange_default_wallets_frame.dart', 'Column', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'Row', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'SizedBox', 'direct-layout-widget'),
  (
    'exchange_default_wallets_frame.dart',
    '_DemoWalletField',
    'private-visual-class',
  ),
  ('exchange_kyc_frame.dart', 'Center', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Column', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Scaffold', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Text', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', '_KycPreviewPage', 'private-visual-class'),
  ('exchange_security_frame.dart', 'BullSnackBar', 'bull-composition'),
  (
    'exchange_settings_frame.dart',
    'ExchangeSettingsPage.onBack',
    'atlas-only-usage',
  ),
  ('exchange_settings_frame.dart', 'BullBottomSheet', 'bull-composition'),
  ('exchange_settings_frame.dart', 'BullButton', 'bull-composition'),
  ('exchange_settings_frame.dart', 'BullIcon', 'bull-composition'),
  ('exchange_settings_frame.dart', 'BullSettingsEntryItem', 'bull-composition'),
  ('exchange_settings_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('exchange_settings_frame.dart', 'BullText', 'bull-composition'),
  ('exchange_settings_frame.dart', 'Column', 'direct-layout-widget'),
  ('exchange_settings_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('exchange_settings_frame.dart', 'Padding', 'direct-layout-widget'),
  ('exchange_settings_frame.dart', 'Row', 'direct-layout-widget'),
  ('import_hardware_frame.dart', 'BullInstructionsSheet', 'bull-composition'),
  (
    'import_hardware_frame.dart',
    '_ImportHardwareFixture',
    'private-visual-class',
  ),
  ('import_home_frame.dart', '_ImportHomeFixture', 'private-visual-class'),
  ('import_mnemonic_frame.dart', 'BullButton', 'bull-composition'),
  ('import_mnemonic_frame.dart', 'BullText', 'bull-composition'),
  ('import_mnemonic_frame.dart', 'Column', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Container', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'ListView', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Padding', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Row', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', '_MnemonicFixture', 'private-visual-class'),
  (
    'import_script_type_frame.dart',
    '_ScriptTypeFixture',
    'private-visual-class',
  ),
  ('import_watch_only_frame.dart', '_WatchOnlyFixture', 'private-visual-class'),
  ('onboarding_physical_recovery_frame.dart', 'BullButton', 'bull-composition'),
  (
    'onboarding_physical_recovery_frame.dart',
    'BullSegmented',
    'bull-composition',
  ),
  ('onboarding_physical_recovery_frame.dart', 'BullText', 'bull-composition'),
  ('onboarding_physical_recovery_frame.dart', 'Column', 'direct-layout-widget'),
  (
    'onboarding_physical_recovery_frame.dart',
    'Container',
    'direct-layout-widget',
  ),
  (
    'onboarding_physical_recovery_frame.dart',
    'Expanded',
    'direct-layout-widget',
  ),
  (
    'onboarding_physical_recovery_frame.dart',
    'Padding',
    'direct-layout-widget',
  ),
  ('onboarding_physical_recovery_frame.dart', 'Row', 'direct-layout-widget'),
  (
    'onboarding_physical_recovery_frame.dart',
    'SingleChildScrollView',
    'direct-layout-widget',
  ),
  (
    'onboarding_physical_recovery_frame.dart',
    'SizedBox',
    'direct-layout-widget',
  ),
  ('onboarding_physical_recovery_frame.dart', 'Text', 'direct-layout-widget'),
  (
    'onboarding_physical_recovery_frame.dart',
    '_RecoveryFormFixture',
    'private-visual-class',
  ),
  ('pin_settings_frame.dart', 'BullPinDots', 'bull-composition'),
  ('pin_settings_frame.dart', '_PinSettingsFixture', 'private-visual-class'),
  ('pin_unlock_frame.dart', 'BullPinDots', 'bull-composition'),
  ('pin_unlock_frame.dart', '_UnlockFixture', 'private-visual-class'),
  ('receive_bitcoin_frame.dart', 'BullAmountInput', 'bull-composition'),
  ('receive_bitcoin_frame.dart', 'BullDialog', 'bull-composition'),
  ('receive_bitcoin_frame.dart', 'BullInvoiceViewer', 'bull-composition'),
  ('receive_bitcoin_frame.dart', 'BullSettingsEntryTile', 'bull-composition'),
  ('receive_bitcoin_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('receive_fixture.dart', 'BullAmountInput', 'bull-composition'),
  ('receive_fixture.dart', 'BullDialog', 'bull-composition'),
  ('receive_fixture.dart', 'BullInvoiceViewer', 'bull-composition'),
  ('receive_fixture.dart', 'BullSettingsEntryTile', 'bull-composition'),
  ('receive_fixture.dart', 'BullSnackBar', 'bull-composition'),
  ('receive_lightning_qr_frame.dart', 'BullAmountScope', 'bull-composition'),
  ('receive_lightning_qr_frame.dart', 'BullAmountSnapshot', 'bull-composition'),
  ('receive_lightning_qr_frame.dart', 'BullBottomSheet', 'bull-composition'),
  ('receive_lightning_qr_frame.dart', 'BullDisclosureLink', 'bull-composition'),
  (
    'receive_lightning_qr_frame.dart',
    '_LightningQrFixture',
    'private-visual-class',
  ),
  ('receive_liquid_frame.dart', 'BullAmountInput', 'bull-composition'),
  ('receive_liquid_frame.dart', 'BullSettingsEntryTile', 'bull-composition'),
  ('receive_liquid_frame.dart', '_LiquidFixture', 'private-visual-class'),
  ('scan_watch_only_frame.dart', 'BullText', 'bull-composition'),
  ('scan_watch_only_frame.dart', 'Center', 'direct-layout-widget'),
  ('scan_watch_only_frame.dart', '_ScannerFixture', 'private-visual-class'),
  ('send_broadcast_frame.dart', '_BroadcastFixture', 'private-visual-class'),
  ('send_broadcast_scan_nfc_frame.dart', 'Center', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'Column', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'Icon', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'Text', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', '_NfcFixture', 'private-visual-class'),
  ('send_broadcast_scan_qr_frame.dart', 'Center', 'direct-layout-widget'),
  ('send_broadcast_scan_qr_frame.dart', 'Container', 'direct-layout-widget'),
  ('send_broadcast_scan_qr_frame.dart', 'Text', 'direct-layout-widget'),
  ('send_broadcast_scan_qr_frame.dart', '_QrFixture', 'private-visual-class'),
  (
    'send_consolidation_frame.dart',
    '_ConsolidationFixture',
    'private-visual-class',
  ),
  ('send_payment_frame.dart', 'BullActionStack', 'bull-composition'),
  ('send_payment_frame.dart', 'BullAmountHero', 'bull-composition'),
  ('send_payment_frame.dart', 'BullBottomSheet', 'bull-composition'),
  ('send_payment_frame.dart', 'BullDetailsTableItem', 'bull-composition'),
  ('send_payment_frame.dart', 'BullFeeLine', 'bull-composition'),
  ('send_payment_frame.dart', 'BullFeeSheet', 'bull-composition'),
  ('send_payment_frame.dart', 'BullIdentifierSheet', 'bull-composition'),
  ('send_payment_frame.dart', 'BullStackAction', 'bull-composition'),
  ('send_payment_frame.dart', 'BullTextLink', 'bull-composition'),
  ('send_replace_by_fee_frame.dart', 'Column', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Icon', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Padding', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Row', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Text', 'direct-layout-widget'),
  (
    'send_replace_by_fee_frame.dart',
    '_ReplaceByFeeFixture',
    'private-visual-class',
  ),
  ('settings_app_frame.dart', 'SettingsListPage.onBack', 'atlas-only-usage'),
  ('settings_app_frame.dart', 'BullLanguagePicker', 'bull-composition'),
  ('settings_app_frame.dart', 'BullPickerChip', 'bull-composition'),
  ('settings_app_frame.dart', 'BullPickerItem', 'bull-composition'),
  ('settings_app_frame.dart', 'BullSettingsEntryItem', 'bull-composition'),
  ('settings_app_frame.dart', 'BullSwitch', 'bull-composition'),
  ('settings_app_frame.dart', '_AppSettingsFixture', 'private-visual-class'),
  ('settings_app_frame.dart', '_ExampleSwitch', 'private-visual-class'),
  ('settings_hub_frame.dart', 'SettingsHubEntry.health', 'atlas-only-usage'),
  ('settings_logs_frame.dart', 'LogSettingsPage.onBack', 'atlas-only-usage'),
  ('settings_logs_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('settings_logs_frame.dart', 'ListView', 'direct-layout-widget'),
  ('settings_logs_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('settings_logs_frame.dart', '_LogsFixture', 'private-visual-class'),
  (
    'settings_payjoin_advanced_frame.dart',
    'PayjoinAdvancedPage.onBack',
    'atlas-only-usage',
  ),
  ('settings_payjoin_advanced_frame.dart', 'BullInputText', 'bull-composition'),
  (
    'settings_payjoin_advanced_frame.dart',
    '_AdvancedFixture',
    'private-visual-class',
  ),
  (
    'settings_payjoin_frame.dart',
    'PayjoinSettingsPage.onBack',
    'atlas-only-usage',
  ),
  ('settings_payjoin_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('settings_payjoin_frame.dart', '_PayjoinFixture', 'private-visual-class'),
  (
    'settings_permissions_frame.dart',
    'PermissionsPage.onBack',
    'atlas-only-usage',
  ),
  (
    'settings_permissions_frame.dart',
    'BullSettingsEntryItem',
    'bull-composition',
  ),
  ('settings_permissions_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('settings_permissions_frame.dart', 'BullSwitch', 'bull-composition'),
  (
    'settings_permissions_frame.dart',
    '_PermissionsFixture',
    'private-visual-class',
  ),
  ('settings_quick_actions_frame.dart', 'BullQuickAction', 'bull-composition'),
  ('settings_quick_actions_frame.dart', 'Container', 'direct-layout-widget'),
  ('settings_quick_actions_frame.dart', 'SizedBox', 'direct-layout-widget'),
  (
    'settings_search_frame.dart',
    'SettingsSearchPage.onBack',
    'atlas-only-usage',
  ),
  (
    'settings_server_fixture.dart',
    'NetworkSettingsPage.onBack',
    'atlas-only-usage',
  ),
  (
    'settings_server_fixture.dart',
    'BullAdvancedOptionsLink',
    'bull-composition',
  ),
  ('settings_server_fixture.dart', 'BullButton', 'bull-composition'),
  ('settings_server_fixture.dart', 'BullPullableBody', 'bull-composition'),
  ('settings_server_fixture.dart', 'BullSegmented', 'bull-composition'),
  ('settings_server_fixture.dart', 'BullSettingsEntryItem', 'bull-composition'),
  ('settings_server_fixture.dart', 'BullSnackBar', 'bull-composition'),
  ('settings_server_fixture.dart', 'Padding', 'direct-layout-widget'),
  ('settings_server_fixture.dart', 'Text', 'direct-layout-widget'),
  (
    'settings_service_status_frame.dart',
    'NetworkSettingsPage.onBack',
    'atlas-only-usage',
  ),
  (
    'settings_service_status_frame.dart',
    'BullPullableBody',
    'bull-composition',
  ),
  ('settings_service_status_frame.dart', 'BullText', 'bull-composition'),
  ('settings_service_status_frame.dart', 'Center', 'direct-layout-widget'),
  ('settings_service_status_frame.dart', 'SizedBox', 'direct-layout-widget'),
  (
    'settings_service_status_frame.dart',
    '_ServiceFixture',
    'private-visual-class',
  ),
  ('settings_tor_frame.dart', 'TorSettingsPage.onBack', 'atlas-only-usage'),
  ('settings_tor_frame.dart', 'BullBottomSheet', 'bull-composition'),
  ('settings_tor_frame.dart', 'BullButton', 'bull-composition'),
  ('settings_tor_frame.dart', 'BullListRow', 'bull-composition'),
  ('settings_tor_frame.dart', 'BullPickerRow', 'bull-composition'),
  ('settings_tor_frame.dart', 'BullPickerSheet', 'bull-composition'),
  ('settings_tor_frame.dart', 'BullSheetContent', 'bull-composition'),
  ('settings_tor_frame.dart', 'BullSnackBar', 'bull-composition'),
  ('settings_tor_frame.dart', 'BullStatusBlock', 'bull-composition'),
  ('settings_tor_frame.dart', 'Column', 'direct-layout-widget'),
  ('settings_tor_frame.dart', '_TorFixture', 'private-visual-class'),
  ('settings_wallet_frame.dart', 'SettingsListPage.onBack', 'atlas-only-usage'),
  ('settings_wallet_frame.dart', 'BullSettingsEntryItem', 'bull-composition'),
  ('signers_fixture.dart', 'BullBottomSheet', 'bull-composition'),
  ('signers_fixture.dart', 'BullInstructionsSheet', 'bull-composition'),
  ('signers_fixture.dart', 'BullSelectableListItem', 'bull-composition'),
  ('signers_fixture.dart', 'BullText', 'bull-composition'),
  ('signers_fixture.dart', 'Column', 'direct-layout-widget'),
  ('signers_fixture.dart', 'Expanded', 'direct-layout-widget'),
  ('signers_fixture.dart', 'Row', 'direct-layout-widget'),
  ('signers_fixture.dart', 'Text', 'direct-layout-widget'),
  ('signers_ledger_frame.dart', 'BullSelectableListItem', 'bull-composition'),
  ('signers_show_psbt_frame.dart', 'BullQrCode', 'bull-composition'),
  ('signers_show_psbt_frame.dart', 'Column', 'direct-layout-widget'),
  ('sp_coins_frame.dart', 'SpCoinsPage.onBack', 'atlas-only-usage'),
  ('sp_coins_frame.dart', 'BullBadge', 'bull-composition'),
  (
    'sp_header_validation_frame.dart',
    'SpHeaderValidationPage.onBack',
    'atlas-only-usage',
  ),
  ('sp_receive_frame.dart', 'SpReceivePage.onBack', 'atlas-only-usage'),
  ('sp_receive_frame.dart', '_SpReceiveFixture', 'private-visual-class'),
  ('sp_scan_frame.dart', 'SpScanPage.onBack', 'atlas-only-usage'),
  ('sp_settings_frame.dart', 'BullButton', 'bull-composition'),
  ('sp_settings_frame.dart', 'BullSettingsEntryItem', 'bull-composition'),
  ('sp_settings_frame.dart', '_SpSettingsFixture', 'private-visual-class'),
  ('sp_setup_frame.dart', 'BullButton', 'bull-composition'),
  ('sp_setup_frame.dart', 'Column', 'direct-layout-widget'),
  ('sp_setup_frame.dart', 'Text', 'direct-layout-widget'),
  ('sp_setup_frame.dart', '_SpSetupFixture', 'private-visual-class'),
  ('sp_transaction_frame.dart', 'BullDetailsTableItem', 'bull-composition'),
  ('sp_transaction_frame.dart', 'SelectableText', 'direct-layout-widget'),
  ('sp_wallet_detail_frame.dart', 'BullAmount', 'bull-composition'),
  ('sp_wallet_detail_frame.dart', 'BullAmountScope', 'bull-composition'),
  ('sp_wallet_detail_frame.dart', 'BullAmountSnapshot', 'bull-composition'),
  (
    'sp_wallet_detail_frame.dart',
    'BullTransactionListItemData',
    'bull-composition',
  ),
  (
    'sp_wallet_detail_frame.dart',
    'BullTransactionStatusRow',
    'bull-composition',
  ),
  ('sp_wallet_detail_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('sp_wallet_detail_frame.dart', 'Text', 'direct-layout-widget'),
  ('sp_wallet_detail_frame.dart', '_SpWalletFixture', 'private-visual-class'),
  ('swap_confirm_frame.dart', 'BullFeeLine', 'bull-composition'),
  ('swap_confirm_frame.dart', 'BullFeeSheet', 'bull-composition'),
  ('swap_confirm_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('swap_frame.dart', 'SwapPage.onBack', 'atlas-only-usage'),
  ('swap_frame.dart', 'BullBottomSheet', 'bull-composition'),
  ('swap_frame.dart', 'BullDropdown', 'bull-composition'),
  ('swap_frame.dart', 'BullInputText', 'bull-composition'),
  ('swap_frame.dart', 'BullPickerItem', 'bull-composition'),
  ('swap_frame.dart', 'BullText', 'bull-composition'),
  ('swap_frame.dart', 'Column', 'direct-layout-widget'),
  ('swap_frame.dart', 'Padding', 'direct-layout-widget'),
  ('swap_frame.dart', '_SwapFixture', 'private-visual-class'),
  ('swap_rescue_frame.dart', 'BullDetailsTableItem', 'bull-composition'),
  ('swap_rescue_frame.dart', 'BullPickerItem', 'bull-composition'),
  ('swap_rescue_frame.dart', '_SwapRescueFixture', 'private-visual-class'),
  ('swap_settings_frame.dart', 'SwapSettingsPage.entries', 'atlas-only-usage'),
  ('swap_settings_frame.dart', 'BullButton', 'bull-composition'),
  ('swap_settings_frame.dart', 'BullSettingsEntryTile', 'bull-composition'),
  ('swap_settings_frame.dart', 'BullText', 'bull-composition'),
  ('swap_settings_frame.dart', 'Column', 'direct-layout-widget'),
  ('swap_settings_frame.dart', '_SwapSettingsFixture', 'private-visual-class'),
  ('tools_bip85_frame.dart', 'Bip85Page.onBack', 'atlas-only-usage'),
  ('tools_fee_source_frame.dart', '_FeeSourceFixture', 'private-visual-class'),
  ('tools_map_frame.dart', 'Align', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'CustomPaint', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'Icon', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'Padding', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'Stack', 'direct-layout-widget'),
  ('tools_map_frame.dart', '_Blocks', 'private-visual-class'),
  ('tools_map_frame.dart', '_OfflineMap', 'private-visual-class'),
  ('tools_price_history_frame.dart', 'BullPickerItem', 'bull-composition'),
  (
    'tools_price_history_frame.dart',
    '_PriceHistoryFixture',
    'private-visual-class',
  ),
  ('transaction_history_frame.dart', 'BullAmount', 'bull-composition'),
  ('transaction_history_frame.dart', 'BullAmountScope', 'bull-composition'),
  ('transaction_history_frame.dart', 'BullAmountSnapshot', 'bull-composition'),
  (
    'transaction_history_frame.dart',
    '_TransactionHistoryFixture',
    'private-visual-class',
  ),
  ('wallet_detail_frame.dart', 'WalletDetailPage.onBack', 'atlas-only-usage'),
  ('wallet_detail_frame.dart', 'BullAmountScope', 'bull-composition'),
  ('wallet_detail_frame.dart', 'BullAmountSnapshot', 'bull-composition'),
  ('wallet_detail_frame.dart', 'BullDisclosureLink', 'bull-composition'),
  ('wallet_detail_frame.dart', 'BullFadingLinearProgress', 'bull-composition'),
  ('wallet_detail_frame.dart', 'BullSettingsEntryTile', 'bull-composition'),
  ('wallet_detail_frame.dart', 'BullTransactionsByDayList', 'bull-composition'),
  ('wallet_detail_frame.dart', 'Padding', 'direct-layout-widget'),
  ('wallet_detail_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('wallet_detail_frame.dart', 'Text', 'direct-layout-widget'),
  ('wallet_detail_frame.dart', '_WalletDetailFixture', 'private-visual-class'),
  ('wallet_home_frame.dart', 'BullAmountScope', 'bull-composition'),
  ('wallet_home_frame.dart', 'BullAmountSnapshot', 'bull-composition'),
  ('wallet_home_frame.dart', 'BullQuickAction', 'bull-composition'),
  ('wallet_home_frame.dart', 'BullQuickActionBar', 'bull-composition'),
  ('wallet_home_frame.dart', 'BullReceiveSendButtons', 'bull-composition'),
  ('wallet_home_frame.dart', 'Scaffold', 'direct-layout-widget'),
  ('wallet_home_frame.dart', 'SizedBox', 'direct-layout-widget'),
};

void main() {
  test('the guard flags named constructors of forbidden widgets', () {
    final found = _violationsIn(
      '''
Widget shrink() => const SizedBox.shrink();
Widget rich() => const Text.rich(TextSpan(text: 'rich'));
Widget fill(Widget child) => const Positioned.fill(child: child);
''',
      file: 'sample_frame.dart',
      usage: _usageOf(),
    );

    expect(found, {
      ('sample_frame.dart', 'Positioned', 'direct-layout-widget'),
      ('sample_frame.dart', 'SizedBox', 'direct-layout-widget'),
      ('sample_frame.dart', 'Text', 'direct-layout-widget'),
    });
  });

  test('the guard flags bull_ui composition in a frame', () {
    final found = _violationsIn(
      '''
Widget plain() => BullBanner(text: 'Atlas');
Widget named() => const BullBadge.compact(text: 'Atlas');
''',
      file: 'sample_frame.dart',
      usage: _usageOf(),
    );

    expect(found, {
      ('sample_frame.dart', 'BullBadge', 'bull-composition'),
      ('sample_frame.dart', 'BullBanner', 'bull-composition'),
    });
  });

  test('the guard flags bull_ui usage the app never mounts', () {
    final found = _violationsIn(
      '''
Widget mounted() =>
    const SharedCard(key: ValueKey('atlas'), title: 'Atlas');
Widget argument() => const SharedCard(title: 'Atlas', subtitle: 'Atlas');
Widget constructor() => const SharedCard.compact(title: 'Atlas');
Widget unused() => const AtlasOnlyCard(title: 'Atlas');
''',
      file: 'sample_frame.dart',
      usage: _usageOf(
        bullUi: [
          '''
class SharedCard {
  const SharedCard({required this.title});
  const SharedCard.compact({required this.title});
}
class AtlasOnlyCard {
  const AtlasOnlyCard({required this.title});
}
''',
        ],
        app: ["Widget app() => const SharedCard(title: 'App');"],
      ),
    );

    expect(found, {
      ('sample_frame.dart', 'AtlasOnlyCard', 'atlas-only-usage'),
      ('sample_frame.dart', 'SharedCard.compact', 'atlas-only-usage'),
      ('sample_frame.dart', 'SharedCard.subtitle', 'atlas-only-usage'),
    });
  });

  test('page frames stay thin and only mount bull_ui usage the app shares', () {
    final usage = _workspaceUsage();
    final pagesDir = Directory(
      p.join(
        atlasRepositoryRoot,
        'packages',
        'atlas',
        'lib',
        'frames',
        'pages',
      ),
    );
    expect(pagesDir.existsSync(), isTrue, reason: pagesDir.path);

    final dartFiles =
        pagesDir
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    final found = <_Violation>{};
    for (final file in dartFiles) {
      final relative = p.posix.joinAll(
        p.split(p.relative(file.path, from: pagesDir.path)),
      );
      if (_excludedInfrastructureFiles.contains(relative)) continue;

      found.addAll(
        _violationsIn(file.readAsStringSync(), file: relative, usage: usage),
      );
    }

    final unexpected = found.difference(_allowedViolations).toList()
      ..sort(_compareViolations);
    final obsolete = _allowedViolations.difference(found).toList()
      ..sort(_compareViolations);

    expect(
      unexpected,
      isEmpty,
      reason:
          'New Atlas-only construction in packages/atlas/lib/frames/pages/ is '
          'forbidden. A frame mounts its package:bull_ui/pages.dart page with '
          'deterministic fixture data: it may not compose kit components '
          '(`bull-composition`), and every bull_ui type, constructor and named '
          'argument it uses (`atlas-only-usage`) must already be used by the app '
          'in lib/, features/ or packages/. Sharing presentation with the app '
          'means teaching the app to use it, not teaching Atlas to:\n'
          '${unexpected.map(_formatViolation).join('\n')}',
    );
    expect(
      obsolete,
      isEmpty,
      reason:
          'These baseline violations were fixed — remove them from '
          '_allowedViolations in packages/atlas/test/atlas_thin_frames_test.dart '
          'so the debt list can only shrink:\n'
          '${obsolete.map(_formatViolation).join('\n')}',
    );
  });
}

int _compareViolations(_Violation a, _Violation b) {
  final byFile = a.$1.compareTo(b.$1);
  if (byFile != 0) return byFile;
  final byRule = a.$3.compareTo(b.$3);
  if (byRule != 0) return byRule;
  return a.$2.compareTo(b.$2);
}

String _formatViolation(_Violation v) => "  ('${v.$1}', '${v.$2}', '${v.$3}'),";

/// Violations found in the unresolved AST of [content], attributed to [file].
Set<_Violation> _violationsIn(
  String content, {
  required String file,
  required _AppUsage usage,
}) {
  final unit = parseString(
    content: content,
    path: file,
    throwIfDiagnostics: false,
  ).unit;
  final found = <_Violation>{};
  unit.visitChildren(_PrivateVisualVisitor(file, found, usage));
  return found;
}

class _PrivateVisualVisitor extends RecursiveAstVisitor<void> {
  final String _file;
  final Set<_Violation> _violations;
  final _AppUsage _usage;

  _PrivateVisualVisitor(this._file, this._violations, this._usage);

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final name = node.namePart.typeName.lexeme;
    if (name.startsWith('_')) {
      final superclass = node.extendsClause?.superclass.name.lexeme;
      if (superclass != null &&
          _forbiddenPrivateSuperclasses.contains(superclass)) {
        _violations.add((_file, name, 'private-visual-class'));
      }
    }
    super.visitClassDeclaration(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.constructorName.type;
    // An explicit `const X.named(...)` is an instance creation whose type is
    // unresolved: the parser keeps `X` as the import prefix and the constructor
    // name as `type.name`. A real import prefix never matches the forbidden
    // widget list, so checking both is unambiguous.
    final prefix = type.importPrefix?.name.lexeme;
    for (final name in [type.name.lexeme, ?prefix]) {
      if (_forbiddenDirectWidgets.contains(name)) {
        _violations.add((_file, name, 'direct-layout-widget'));
      }
    }
    _checkUsage(_readings(type), node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    if (target == null) {
      final name = node.methodName.name;
      if (_forbiddenDirectWidgets.contains(name)) {
        _violations.add((_file, name, 'direct-layout-widget'));
      }
    } else if (target is SimpleIdentifier &&
        _forbiddenDirectWidgets.contains(target.name) &&
        !_ignoredStaticLookups.contains(node.methodName.name)) {
      _violations.add((_file, target.name, 'direct-layout-widget'));
    }
    _checkUsage(_invocationReadings(node), node.argumentList);
    super.visitMethodInvocation(node);
  }

  /// Applies the two usage rules to every way [readings] may name a class.
  ///
  /// Reading an expression twice is what lets the rules stay syntactic: only the
  /// reading that names a `Bull*` type or a class declared under
  /// `packages/bull_ui/lib/` produces a violation, so a genuine import prefix
  /// or a method call that happens to share a component's name is ignored.
  void _checkUsage(Iterable<_Instantiation> readings, ArgumentList arguments) {
    for (final reading in readings) {
      if (reading.type.startsWith('Bull')) {
        _violations.add((_file, reading.type, 'bull-composition'));
        continue;
      }
      if (!_usage.bullUiClasses.contains(reading.type)) continue;
      if (!_usage.uses(reading)) {
        _violations.add((_file, _constructorKey(reading), 'atlas-only-usage'));
        continue;
      }
      for (final argument in _namedArguments(arguments)) {
        if (_ignoredUsageArguments.contains(argument)) continue;
        if (!_usage.passes(reading, argument)) {
          _violations.add((
            _file,
            '${_constructorKey(reading)}.$argument',
            'atlas-only-usage',
          ));
        }
      }
    }
  }
}

/// Named arguments an [ArgumentList] passes explicitly.
Set<String> _namedArguments(ArgumentList arguments) => {
  for (final argument in arguments.arguments)
    if (argument is NamedArgument) argument.name.lexeme,
};

/// One way to read the class and constructor an unresolved expression may
/// instantiate.
typedef _Instantiation = ({String type, String? constructor});

/// How an unresolved [NamedType] may be read.
///
/// The parser cannot resolve a type, and it keeps an explicit `const
/// X.named(...)` and a genuine import prefix in different places: for `const
/// Text.rich(...)` the class sits in `importPrefix` and the constructor in
/// `name`, while for `const ui.Text(...)` the prefix sits in `importPrefix`.
/// Both readings are offered so the caller keeps the one that names a declared
/// or forbidden class; a class in `name` reads as the unnamed constructor, but
/// the same name also reads as the class of the prefixed form.
List<_Instantiation> _readings(NamedType type) => [
  (type: type.name.lexeme, constructor: null),
  if (type.importPrefix?.name.lexeme case final prefix?)
    (type: prefix, constructor: type.name.lexeme),
];

/// How an unresolved [MethodInvocation] may instantiate a class.
///
/// Without a resolved element, `X(...)` and `X.named(...)` are indistinguishable
/// from a top-level function call and a static method call, so both readings are
/// offered and the same declared-class filter applies.
List<_Instantiation> _invocationReadings(MethodInvocation node) {
  final name = node.methodName.name;
  final target = node.target;
  if (target == null) return [(type: name, constructor: null)];
  if (target is! SimpleIdentifier) return const [];
  return [
    (type: target.name, constructor: name),
    (type: name, constructor: null),
  ];
}

String _constructorKey(_Instantiation instantiation) =>
    instantiation.constructor == null
    ? instantiation.type
    : '${instantiation.type}.${instantiation.constructor}';

/// How the workspace outside Atlas instantiates `package:bull_ui`.
///
/// A frame may only mount bull_ui code the app already uses. A widget, a
/// constructor or a named argument whose only caller is Atlas is presentation
/// the app does not have, so the catalog would claim parity it never shipped.
final class _AppUsage {
  _AppUsage(this.bullUiClasses, this.constructors);

  /// Public classes declared under `packages/bull_ui/lib/`.
  final Set<String> bullUiClasses;

  /// `Type` or `Type.named` mapped to the named arguments passed at least once.
  final Map<String, Set<String>> constructors;

  bool uses(_Instantiation instantiation) =>
      constructors.containsKey(_constructorKey(instantiation));

  bool passes(_Instantiation instantiation, String argument) =>
      constructors[_constructorKey(instantiation)]?.contains(argument) ?? false;
}

/// Records every constructor [sources] instantiate and every named argument
/// they pass to it.
final class _AppUsageCollector extends RecursiveAstVisitor<void> {
  _AppUsageCollector(this._constructors);

  final Map<String, Set<String>> _constructors;

  void _record(Iterable<_Instantiation> readings, ArgumentList arguments) {
    final passed = _namedArguments(arguments);
    for (final reading in readings) {
      _constructors
          .putIfAbsent(_constructorKey(reading), () => {})
          .addAll(passed);
    }
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _record(_readings(node.constructorName.type), node.argumentList);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _record(_invocationReadings(node), node.argumentList);
    super.visitMethodInvocation(node);
  }
}

/// Public class names declared in the unresolved [content], attributed to
/// [path] for diagnostics.
Set<String> _publicClassesIn(String content, {String path = 'snippet.dart'}) {
  final unit = parseString(
    content: content,
    path: path,
    throwIfDiagnostics: false,
  ).unit;
  final names = <String>{};
  for (final declaration in unit.declarations) {
    if (declaration is! ClassDeclaration) continue;
    final name = declaration.namePart.typeName.lexeme;
    if (!name.startsWith('_')) names.add(name);
  }
  return names;
}

Map<String, Set<String>> _constructorsUsedIn(Iterable<String> sources) {
  final constructors = <String, Set<String>>{};
  for (final content in sources) {
    parseString(
      content: content,
      throwIfDiagnostics: false,
    ).unit.visitChildren(_AppUsageCollector(constructors));
  }
  return constructors;
}

/// Usage assembled from source excerpts, for the visitor tests.
_AppUsage _usageOf({
  List<String> bullUi = const [],
  List<String> app = const [],
}) => _AppUsage({
  for (final source in bullUi) ..._publicClassesIn(source),
}, _constructorsUsedIn(app));

/// Usage observed in the whole workspace, for the catalogue-wide test.
///
/// The corpus is the app itself: the root `lib/`, every `features/` and
/// `packages/` member `lib/`, Atlas excepted (it must not count its own usage
/// as proof) along with `bull_ui_catalogue`. `packages/bull_ui` is excluded
/// too, because a component composed only inside another bull_ui component
/// proves nothing about the app using it, and that chain is exactly how
/// Atlas-only presentation hides. The one exception is `packages/bull_ui/lib/
/// pages/`: those are the screens the app mounts and the frames render, so
/// their internal composition is app usage.
_AppUsage _workspaceUsage() {
  final root = atlasRepositoryRoot;
  final bullUiLib = Directory(p.join(root, 'packages', 'bull_ui', 'lib'));
  return _AppUsage(
    {
      for (final file in _dartFiles(bullUiLib))
        ..._publicClassesIn(
          file.readAsStringSync(),
          path: p.relative(file.path, from: root),
        ),
    },
    _constructorsUsedIn(
      _appCorpusFiles(root).map((file) => file.readAsStringSync()),
    ),
  );
}

Iterable<File> _appCorpusFiles(String root) {
  final candidates = <File>[
    ..._dartFiles(Directory(p.join(root, 'lib'))),
    ..._libraryDartFiles(Directory(p.join(root, 'features')), root),
    ..._libraryDartFiles(Directory(p.join(root, 'packages')), root),
    ..._dartFiles(
      Directory(p.join(root, 'packages', 'bull_ui', 'lib', 'pages')),
    ),
  ];
  return candidates.where((file) {
    final relative = p.posix.joinAll(
      p.split(p.relative(file.path, from: root)),
    );
    if (relative.startsWith('packages/atlas/')) return false;
    if (relative.startsWith('packages/bull_ui_catalogue/')) return false;
    if (relative.startsWith('packages/bull_ui/')) {
      return relative.startsWith('packages/bull_ui/lib/pages/');
    }
    return true;
  });
}

Iterable<File> _dartFiles(Directory directory) => directory.existsSync()
    ? directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
    : const [];

/// `.dart` files under one member's own `lib/` directory.
Iterable<File> _libraryDartFiles(Directory member, String root) =>
    _dartFiles(member).where(
      (file) => p.posix
          .joinAll(p.split(p.relative(file.path, from: root)))
          .split('/')
          .contains('lib'),
    );
