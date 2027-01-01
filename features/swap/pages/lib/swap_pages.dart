/// Swap presentation: the swap pages and the whole swap localization catalogue.
library;

export 'generated/l10n/swap_localizations.dart';
export 'src/ark_swap_page.dart' show ArkSwapPage;
export 'src/autoswap_settings_page.dart'
    show
        AutoSwapBalanceInput,
        AutoSwapMaxFeeFieldData,
        AutoSwapSettingsPage,
        AutoSwapTargetFieldData,
        AutoSwapTriggerFieldData,
        AutoSwapWalletFieldData,
        AutoSwapWalletOption;
export 'src/swap_advanced_options_content.dart' show SwapAdvancedOptionsContent;
export 'src/swap_confirm_page.dart'
    show
        SwapConfirmAction,
        SwapConfirmDestination,
        SwapConfirmInternalReview,
        SwapConfirmPage,
        SwapFeeBreakdown,
        SwapFeeItem,
        SwapFeeLineKind;
export 'src/swap_page.dart'
    show
        SwapAmountAboveMaximum,
        SwapAmountBelowMinimum,
        SwapAmountError,
        SwapAmountField,
        SwapAmountInsufficientFunds,
        SwapAvailableBalance,
        SwapCurrencyQuote,
        SwapFormErrorContent,
        SwapPage,
        SwapWalletOption,
        SwapWalletPairField;
export 'src/swap_rescue_page.dart'
    show
        SwapRescueDetails,
        SwapRescuePage,
        SwapRescueWalletOption,
        SwapRescueWarningKind;
export 'src/swap_restore_page.dart'
    show SwapRestoreKind, SwapRestorePage, SwapRestoreRowData;
export 'src/swap_server_editor_content.dart'
    show
        SwapServerEditorContent,
        SwapServerEditorField,
        SwapServerTestContent,
        SwapServerTestOutcome;
export 'src/swaps_settings_page.dart'
    show
        SwapAutoSwapEditorData,
        SwapProviderOverrideData,
        SwapServerSettingData,
        SwapSettingToggleData,
        SwapsSettingsPage;
// The app's generated Novlang delegate subclasses these locale implementations.
export 'generated/l10n/swap_localizations_ar.dart';
export 'generated/l10n/swap_localizations_as.dart';
export 'generated/l10n/swap_localizations_bg.dart';
export 'generated/l10n/swap_localizations_bn.dart';
export 'generated/l10n/swap_localizations_cs.dart';
export 'generated/l10n/swap_localizations_de.dart';
export 'generated/l10n/swap_localizations_el.dart';
export 'generated/l10n/swap_localizations_en.dart';
export 'generated/l10n/swap_localizations_es.dart';
export 'generated/l10n/swap_localizations_fa.dart';
export 'generated/l10n/swap_localizations_fi.dart';
export 'generated/l10n/swap_localizations_fr.dart';
export 'generated/l10n/swap_localizations_hi.dart';
export 'generated/l10n/swap_localizations_hy.dart';
export 'generated/l10n/swap_localizations_it.dart';
export 'generated/l10n/swap_localizations_ka.dart';
export 'generated/l10n/swap_localizations_ko.dart';
export 'generated/l10n/swap_localizations_pt.dart';
export 'generated/l10n/swap_localizations_ru.dart';
export 'generated/l10n/swap_localizations_sw.dart';
export 'generated/l10n/swap_localizations_th.dart';
export 'generated/l10n/swap_localizations_tr.dart';
export 'generated/l10n/swap_localizations_uk.dart';
export 'generated/l10n/swap_localizations_vi.dart';
export 'generated/l10n/swap_localizations_zh.dart';
