import 'package:bull_ui/bull_ui.dart'
    show BullUiLocalizations, lookupBullUiLocalizations;
import 'package:flutter/widgets.dart';

import '../../../generated/l10n/exchange_localizations.dart';
import '../exchange_settings_route.dart';

extension ExchangeSettingsGroupCopy on ExchangeSettingsGroup {
  String title(ExchangeLocalizations loc) => switch (this) {
    ExchangeSettingsGroup.account => loc.exchangeSettingsAccountGroup,
    ExchangeSettingsGroup.payments => loc.exchangeSettingsPaymentsGroup,
    ExchangeSettingsGroup.accountSettings => loc.settingsAccountSettingsTitle,
  };
}

enum ExchangeSettingsItem {
  information,
  security,
  statistics,
  referrals,
  recipients,
  defaultWallets,
  transactions,
  preferences,
  secureUpload;

  ExchangeSettingsGroup get group => switch (this) {
    information ||
    security ||
    statistics ||
    referrals => ExchangeSettingsGroup.account,
    recipients ||
    defaultWallets ||
    transactions => ExchangeSettingsGroup.payments,
    preferences || secureUpload => ExchangeSettingsGroup.accountSettings,
  };

  /// Titles that belong to a page read the page's own copy, [ui].
  String title(ExchangeLocalizations loc, BullUiLocalizations ui) =>
      switch (this) {
        information => loc.exchangeAccountInfoTitle,
        security => ui.exchangeSettingsSecuritySettingsTitle,
        statistics => loc.exchangeStatisticsTitle,
        referrals => loc.exchangeSettingsReferralsTitle,
        recipients => loc.exchangeSettingsRecipientsTitle,
        defaultWallets => loc.exchangeBitcoinWalletsTitle,
        transactions => loc.exchangeSettingsTransactionsTitle,
        preferences => loc.settingsAppSettingsTitle,
        secureUpload => loc.exchangeFileUploadTitle,
      };

  String? subtitle(ExchangeLocalizations loc) => switch (this) {
    security => loc.exchangeSettingsSecuritySubtitle,
    preferences => loc.exchangeSettingsPreferencesSubtitle,
    _ => null,
  };
}

/// Localized search copy for the host Settings catalogue. The host decides
/// whether the caller can currently use the account sections.
Iterable<
  ({
    String id,
    ExchangeSettingsGroup group,
    String groupTitle,
    String title,
    List<String> keywords,
  })
>
exchangeSettingsSearchEntries(String localeName) sync* {
  final tag = localeName.replaceAll('_', '-').toLowerCase();
  final supported = ExchangeLocalizations.supportedLocales;
  final language = Locale(tag.split('-').first);
  final locale =
      supported
          .where((value) => value.toLanguageTag().toLowerCase() == tag)
          .firstOrNull ??
      (supported.contains(language) ? language : const Locale('en'));
  final loc = lookupExchangeLocalizations(locale);
  final english = lookupExchangeLocalizations(const Locale('en'));
  final ui = lookupBullUiLocalizations(
    BullUiLocalizations.supportedLocales.contains(locale)
        ? locale
        : (BullUiLocalizations.supportedLocales.contains(language)
              ? language
              : const Locale('en')),
  );
  final uiEnglish = lookupBullUiLocalizations(const Locale('en'));
  for (final group in ExchangeSettingsGroup.values) {
    yield (
      id: group.name,
      group: group,
      groupTitle: group.title(loc),
      title: group.title(loc),
      keywords: [group.title(english)],
    );
    for (final item in ExchangeSettingsItem.values.where(
      (item) => item.group == group,
    )) {
      yield (
        id: item.name,
        group: group,
        groupTitle: group.title(loc),
        title: item.title(loc, ui),
        keywords: [
          item.title(english, uiEnglish),
          ?item.subtitle(loc),
          ?item.subtitle(english),
          if (item == ExchangeSettingsItem.preferences) 'App Settings',
        ],
      );
    }
  }
}
