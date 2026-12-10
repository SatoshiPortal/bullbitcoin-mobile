/// Presentational app pages shared by the wallet and its dev atlas.
///
/// Import this single barrel. A page takes resolved data, already-translated
/// copy and callbacks; the owning feature keeps the bloc, the use cases, the
/// navigation and the localization. `README.md` states the full contract,
/// including the accessibility rules every page must meet and the
/// web-compilability constraint the guard test enforces.
library;

export 'src/access/pin_unlock_view.dart' show PinUnlockView;
export 'src/backups/backup_help_sheet.dart'
    show BackupHelpCopy, BackupHelpSheet;
export 'src/backups/backup_options_view.dart'
    show BackupOptionData, BackupOptionsView;
export 'src/onboarding/onboarding_splash_view.dart' show OnboardingSplashView;
export 'src/send/payment_review_view.dart' show PaymentReviewView;
export 'src/settings/settings_hub_view.dart'
    show
        SettingsEntryHealth,
        SettingsHealthIcon,
        SettingsHubEntry,
        SettingsHubView;
