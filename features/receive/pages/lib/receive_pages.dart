/// Presentational pages and shared copy.
library;

export 'generated/l10n/receive_localizations.dart';
// The app's generated Novlang delegate subclasses these locale implementations.
export 'generated/l10n/receive_localizations_ar.dart';
export 'generated/l10n/receive_localizations_as.dart';
export 'generated/l10n/receive_localizations_bg.dart';
export 'generated/l10n/receive_localizations_bn.dart';
export 'generated/l10n/receive_localizations_cs.dart';
export 'generated/l10n/receive_localizations_de.dart';
export 'generated/l10n/receive_localizations_el.dart';
export 'generated/l10n/receive_localizations_en.dart';
export 'generated/l10n/receive_localizations_es.dart';
export 'generated/l10n/receive_localizations_fa.dart';
export 'generated/l10n/receive_localizations_fi.dart';
export 'generated/l10n/receive_localizations_fr.dart';
export 'generated/l10n/receive_localizations_hi.dart';
export 'generated/l10n/receive_localizations_hy.dart';
export 'generated/l10n/receive_localizations_it.dart';
export 'generated/l10n/receive_localizations_ka.dart';
export 'generated/l10n/receive_localizations_ko.dart';
export 'generated/l10n/receive_localizations_pt.dart';
export 'generated/l10n/receive_localizations_ru.dart';
export 'generated/l10n/receive_localizations_sw.dart';
export 'generated/l10n/receive_localizations_th.dart';
export 'generated/l10n/receive_localizations_tr.dart';
export 'generated/l10n/receive_localizations_uk.dart';
export 'generated/l10n/receive_localizations_vi.dart';
export 'generated/l10n/receive_localizations_zh.dart';
export 'src/receive_address_sheet.dart' show ReceiveAddressSheet;
export 'src/receive_advanced_settings_sheet.dart'
    show
        ReceiveAddressNumberRow,
        ReceiveAdvancedSettingsSheet,
        ReceiveLabelsField,
        ReceiveAdvancedSettingsTile,
        ReceiveNewAddressTile,
        ReceiveNoteError,
        ReceiveNoteForbiddenCharacter,
        ReceiveNoteTooLong,
        ReceivePayjoinSubtitle,
        ReceivePayjoinTile,
        ReceiveWalletChoice,
        ReceiveWalletField;
export 'src/receive_amount_page.dart'
    show
        ReceiveAmountAction,
        ReceiveAmountLimitWarning,
        ReceiveAmountLimits,
        ReceiveAmountPage;
export 'src/receive_controls.dart'
    show
        ReceiveAmountField,
        ReceiveAmountQuote,
        ReceiveAmountRequestRow,
        ReceiveAmountRequestSheet,
        ReceiveInvoicePreview,
        ReceiveLiquidDisclosure,
        showReceiveCopiedMessage;
export 'src/receive_qr_page.dart'
    show
        ReceiveAmountData,
        ReceiveFeeItem,
        ReceiveFeeKind,
        ReceiveFeeReferenceKind,
        ReceiveFeeWarning,
        ReceiveFeeWarningKind,
        ReceiveFeesSection,
        ReceiveInvoiceData,
        ReceiveQrPage;
export 'src/receive_scaffold_page.dart'
    show ReceiveNetworkMethod, ReceiveNetworkPage, ReceiveScaffoldPage;
