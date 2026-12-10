/// Presentational app pages shared by the wallet and its dev atlas.
///
/// Import this single barrel. A page takes resolved data, already-translated
/// copy and callbacks; the owning feature keeps the bloc, the use cases, the
/// navigation and the localization. `README.md` states the full contract,
/// including the accessibility rules every page must meet and the
/// web-compilability constraint the guard test enforces.
library;

export 'pages/access/pin_entry_view.dart' show PinEntryStep, PinEntryView;
export 'pages/access/pin_setting_progress_view.dart'
    show PinSettingProgressView;
export 'pages/access/pin_settings_view.dart' show PinSettingsView;
export 'pages/access/pin_unlock_view.dart' show PinUnlockView;
export 'pages/accounts/address_card_view.dart' show AddressCardView;
export 'pages/accounts/addresses_view.dart' show AddressesView;
export 'pages/accounts/wallet_details_view.dart'
    show WalletDetailsFieldData, WalletDetailsView;
export 'pages/activity/export_transactions_view.dart'
    show ExportDateFieldData, ExportTransactionsView;
export 'pages/activity/pending_transaction_view.dart'
    show
        PendingTransactionData,
        PendingTransactionView,
        TransactionPaymentStatusData,
        TransactionPaymentStatusView;
export 'pages/ark/ark_account_view.dart'
    show ArkAccountCopy, ArkAccountData, ArkAccountView;
export 'pages/ark/ark_activity_view.dart'
    show
        ArkActivityCopy,
        ArkActivityData,
        ArkActivityGroupData,
        ArkActivityRowData,
        ArkActivityTile,
        ArkActivityTone,
        ArkActivityView;
export 'pages/ark/ark_board_amount_view.dart'
    show ArkBoardAmountCopy, ArkBoardAmountData, ArkBoardAmountView;
export 'pages/ark/ark_board_view.dart'
    show ArkBoardData, ArkBoardReviewData, ArkBoardView;
export 'pages/ark/ark_claim_recovery_view.dart'
    show ArkClaimRecoveryCopy, ArkClaimRecoveryData, ArkClaimRecoveryView;
export 'pages/ark/ark_exit_request_view.dart'
    show
        ArkExitChoiceData,
        ArkExitEstimateData,
        ArkExitRequestCopy,
        ArkExitRequestData,
        ArkExitRequestView;
export 'pages/ark/ark_exit_steps.dart'
    show ArkExitStep, ArkExitStepState, ArkExitSteps, ArkExitStepsCopy;
export 'pages/ark/ark_exits_view.dart'
    show
        ArkExitDetailData,
        ArkExitRowData,
        ArkExitTone,
        ArkExitsCopy,
        ArkExitsData,
        ArkExitsView;
export 'pages/ark/ark_information_view.dart'
    show
        ArkInformationCopy,
        ArkInformationData,
        ArkInformationRowData,
        ArkInformationSectionData,
        ArkInformationView;
export 'pages/ark/ark_movement_details_view.dart'
    show
        ArkMovementDetailRowData,
        ArkMovementDetailsCopy,
        ArkMovementDetailsData,
        ArkMovementDetailsView;
export 'pages/ark/ark_operation_review_view.dart'
    show ArkOperationReviewCopy, ArkOperationReviewData, ArkOperationReviewView;
export 'pages/ark/ark_payment_view.dart'
    show ArkPaymentCopy, ArkPaymentData, ArkPaymentView, ArkPaymentViewStep;
export 'pages/ark/ark_receive_view.dart'
    show ArkReceiveCopy, ArkReceiveData, ArkReceiveView;
export 'pages/ark/ark_review_facts.dart'
    show ArkReviewFact, ArkReviewFacts, ArkReviewHeader;
export 'pages/ark/ark_settings_view.dart'
    show ArkNextRoundCard, ArkSettingsCopy, ArkSettingsData, ArkSettingsView;
export 'pages/ark/ark_unavailable_view.dart'
    show ArkUnavailableData, ArkUnavailableView;
export 'pages/ark/ark_vtxo_details_view.dart'
    show
        ArkVtxoDetailRowData,
        ArkVtxoDetailTone,
        ArkVtxoDetailsCopy,
        ArkVtxoDetailsData,
        ArkVtxoDetailsView;
export 'pages/ark/ark_vtxos_view.dart'
    show
        ArkVtxoFilterData,
        ArkVtxoRowData,
        ArkVtxoSummaryData,
        ArkVtxoTone,
        ArkVtxosCopy,
        ArkVtxosData,
        ArkVtxosView;
export 'pages/backup/backup_settings_view.dart' show BackupSettingsView;
export 'pages/backup/physical_backup_view.dart' show PhysicalBackupView;
export 'pages/backup/seed_viewer_view.dart' show SeedViewerView;
export 'pages/backups/backup_help_sheet.dart'
    show BackupHelpCopy, BackupHelpSheet;
export 'pages/backups/backup_metadata_intro_view.dart'
    show BackupMetadataIntroData, BackupMetadataIntroView;
export 'pages/backups/backup_metadata_layout.dart'
    show
        BackupActions,
        BackupFact,
        BackupFactsCard,
        BackupInlineAction,
        BackupOutcome,
        BackupPage,
        BackupPickerRow,
        BackupSectionTitle,
        BackupSwitchRow;
export 'pages/backups/backup_metadata_management_view.dart'
    show
        BackupMetadataFactData,
        BackupMetadataManagementData,
        BackupMetadataManagementState,
        BackupMetadataManagementView;
export 'pages/backups/backup_options_view.dart'
    show BackupOptionData, BackupOptionsView;
export 'pages/backups/recoverbull_settings_view.dart'
    show
        RecoverBullSettingsCopy,
        RecoverBullSettingsData,
        RecoverBullSettingsView;
export 'pages/coins/coin_selection_view.dart'
    show CoinSelectionCopy, CoinSelectionRowData, CoinSelectionView;
export 'pages/coins/coins_entry_subtitle_view.dart' show CoinsEntrySubtitleView;
export 'pages/coins/coins_entry_view.dart' show CoinsEntryView;
export 'pages/coins/coins_selection_bar.dart' show CoinsSelectionActionsData;
export 'pages/coins/coins_summary_bar.dart' show CoinsSummaryData;
export 'pages/coins/coins_view.dart'
    show CoinFilterChipData, CoinsView, CoinsViewCopy, CoinsViewStatus;
export 'pages/coins/freeze_confirm_dialog.dart' show FreezeConfirmDialog;
export 'pages/coins/utxo_tile.dart' show CoinRowData;
export 'pages/exchange/exchange_accelerate_view.dart'
    show ExchangeAccelerateView;
export 'pages/exchange/exchange_access_view.dart' show ExchangeAccessView;
export 'pages/exchange/exchange_account_info_view.dart'
    show ExchangeAccountField, ExchangeAccountInfoView;
export 'pages/exchange/exchange_app_settings_view.dart'
    show ExchangeAppSettingsView;
export 'pages/exchange/exchange_auth_view.dart' show ExchangeAuthView;
export 'pages/exchange/exchange_dashboard_view.dart'
    show ExchangeDashboardTopView, ExchangeDashboardView;
export 'pages/exchange/exchange_default_wallets_view.dart'
    show ExchangeDefaultWalletsEditorView, ExchangeDefaultWalletsView;
export 'pages/exchange/exchange_kyc_view.dart' show ExchangeKycView;
export 'pages/exchange/exchange_landing_view.dart'
    show ExchangeLandingData, ExchangeLandingView;
export 'pages/exchange/exchange_referrals_view.dart' show ExchangeReferralsView;
export 'pages/exchange/exchange_security_view.dart' show ExchangeSecurityView;
export 'pages/exchange/exchange_settings_view.dart'
    show ExchangeSettingsEntry, ExchangeSettingsView;
export 'pages/exchange/exchange_statistics_view.dart'
    show
        ExchangeBillerStat,
        ExchangeStatisticsCopy,
        ExchangeStatisticsData,
        ExchangeStatisticsView;
export 'pages/import/import_hardware_view.dart'
    show ImportHardwareActionData, ImportHardwareView;
export 'pages/import/import_home_view.dart'
    show ImportHomeActionData, ImportHomeView;
export 'pages/import/import_mnemonic_view.dart' show ImportMnemonicView;
export 'pages/import/import_script_type_view.dart'
    show ImportScriptTypeData, ImportScriptTypeView;
export 'pages/import/import_watch_only_view.dart' show ImportWatchOnlyView;
export 'pages/import/scan_watch_only_view.dart' show ScanWatchOnlyView;
export 'pages/move/ark_swap_view.dart' show ArkSwapView;
export 'pages/move/autoswap_settings_view.dart' show AutoSwapSettingsView;
export 'pages/move/swap_confirm_view.dart' show SwapConfirmView;
export 'pages/move/swap_rescue_view.dart' show SwapRescueView;
export 'pages/move/swap_restore_view.dart'
    show SwapRestoreRowData, SwapRestoreView;
export 'pages/move/swap_settings_view.dart' show SwapSettingsView;
export 'pages/move/swap_view.dart' show SwapView;
export 'pages/onboarding/onboarding_physical_recovery_view.dart'
    show OnboardingPhysicalRecoveryView;
export 'pages/onboarding/onboarding_recover_options_view.dart'
    show OnboardingRecoverOptionsView;
export 'pages/onboarding/onboarding_splash_view.dart' show OnboardingSplashView;
export 'pages/overview/eye_toggle.dart' show EyeToggle;
export 'pages/overview/home_warning_carousel.dart'
    show
        HomeNetworkWarning,
        HomeWarningCarousel,
        HomeWarningCopy,
        HomeWarningDestination;
export 'pages/overview/wallet_card.dart' show WalletCard, WalletCardFiatBuilder;
export 'pages/overview/wallet_card_list.dart'
    show WalletCardData, WalletCardList;
export 'pages/overview/wallet_detail_balance_amount.dart'
    show WalletDetailBalanceAmount;
export 'pages/overview/wallet_detail_balance_card.dart'
    show WalletDetailBalanceCard;
export 'pages/overview/wallet_detail_view.dart'
    show WalletDetailData, WalletDetailView;
export 'pages/overview/wallet_home_app_bar.dart' show WalletHomeAppBar;
export 'pages/overview/wallet_home_top_section.dart' show WalletHomeTopSection;
export 'pages/overview/wallet_home_view.dart' show WalletHomeView;
export 'pages/overview/wallet_refresh_body.dart' show WalletRefreshBody;
export 'pages/receive/receive_amount_view.dart' show ReceiveAmountView;
export 'pages/receive/receive_enlarged_qr_view.dart' show ReceiveEnlargedQrView;
export 'pages/receive/receive_qr_view.dart'
    show
        ReceiveAmountData,
        ReceiveFeeData,
        ReceiveFeeWarningData,
        ReceiveFeesView,
        ReceiveInvoiceData,
        ReceiveQrView;
export 'pages/receive/receive_scaffold_view.dart'
    show ReceiveNetworkView, ReceiveScaffoldView;
export 'pages/send/broadcast_scan_nfc_view.dart' show BroadcastScanNfcView;
export 'pages/send/broadcast_scan_qr_view.dart' show BroadcastScanQrView;
export 'pages/send/broadcast_signed_tx_view.dart' show BroadcastSignedTxView;
export 'pages/send/consolidation_view.dart'
    show
        ConsolidationCopy,
        ConsolidationReviewData,
        ConsolidationView,
        ConsolidationViewStatus;
export 'pages/send/payment_review_view.dart' show PaymentReviewView;
export 'pages/signers/show_psbt_view.dart' show ShowPsbtData, ShowPsbtView;
export 'pages/signers/bitbox_action_view.dart' show BitBoxActionView;
export 'pages/signers/ledger_action_view.dart' show LedgerActionView;
export 'pages/signers/signer_action_layout.dart'
    show
        SignerActionControl,
        SignerActionCopy,
        SignerWalletType,
        SignerWalletTypeSheet;
export 'pages/send/replace_by_fee_view.dart'
    show ReplaceByFeeOptionsData, ReplaceByFeeView;
export 'pages/settings/log_settings_view.dart'
    show LogLineView, LogSettingsView, LogsFilterButton, LogsListView;
export 'pages/settings/network_settings_view.dart'
    show NetworkSettingsView, ServiceIndicator, ServiceStatusRow;
export 'pages/settings/payjoin_advanced_view.dart'
    show PayjoinAdvancedView, PayjoinThreshold;
export 'pages/settings/payjoin_settings_view.dart'
    show PayjoinSettingsView, PayjoinSwitchData;
export 'pages/settings/permissions_view.dart'
    show BackgroundPermissionsView, PermissionsView;
export 'pages/settings/quick_actions_settings_view.dart'
    show QuickActionsEditorView, QuickActionsSettingsView;
export 'pages/settings/settings_hub_view.dart'
    show
        SettingsEntryHealth,
        SettingsHealthIcon,
        SettingsHubEntry,
        SettingsHubView;
export 'pages/settings/settings_list_view.dart' show SettingsListView;
export 'pages/settings/settings_search_view.dart'
    show SettingsSearchPageView, SettingsSearchResult;
export 'pages/settings/tor_settings_view.dart'
    show TorProxyView, TorSettingsView;
export 'pages/tools/bip85_view.dart' show Bip85View;
export 'pages/tools/fee_source_view.dart' show FeeSourceView;
export 'pages/tools/labels_view.dart' show LabelsView;
export 'pages/tools/merchant_map_view.dart' show MerchantMapView;
export 'pages/tools/price_history_view.dart' show PriceHistoryView;
export 'pages/tools/silent/sp_backend_form_view.dart'
    show SpBackendFieldData, SpBackendFormView, SpBackendTestDisplay;
export 'pages/tools/silent/sp_coins_view.dart' show SpCoinRowData, SpCoinsView;
export 'pages/tools/silent/sp_header_validation_view.dart'
    show SpHeaderValidationView;
export 'pages/tools/silent/sp_receive_view.dart'
    show SpReceiveCopy, SpReceiveView;
export 'pages/tools/silent/sp_scan_view.dart'
    show
        SpScanHeightTick,
        SpScanProgressView,
        SpScanStartView,
        SpScanStatusKind,
        SpScanStatusView,
        SpScanView;
export 'pages/tools/silent/sp_settings_view.dart'
    show SpSettingsCopy, SpSettingsView;
export 'pages/tools/silent/sp_setup_view.dart'
    show SpScanStartOptions, SpSetupView;
export 'pages/tools/silent/sp_transaction_view.dart' show SpTransactionView;
export 'pages/tools/silent/sp_wallet_detail_view.dart'
    show SpActivityRow, SpWalletDetailCopy, SpWalletDetailView;
export 'pages/transactions/transaction_details_table.dart'
    show
        TransactionDetailsExplanation,
        TransactionDetailsFeeBreakdown,
        TransactionDetailsId,
        TransactionDetailsRow,
        TransactionDetailsTableView;
export 'pages/transactions/transaction_details_view.dart'
    show
        TransactionDetailsContent,
        TransactionDetailsPageView,
        TransactionDetailsWaitingView;
export 'pages/transactions/transaction_history_view.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryFilterData,
        TransactionHistoryRow,
        TransactionHistoryRowBuilder,
        TransactionHistoryRowData,
        TransactionHistoryStatusData,
        TransactionHistoryView;
export 'pages/views/views_view.dart'
    show ViewsBackgroundData, ViewsCopy, ViewsRowData, ViewsView;
