import 'package:fees_pages/fees_pages.dart' show FeesLocalizations;
import 'package:overview_pages/overview_pages.dart' show OverviewLocalizations;
import 'package:views_pages/views_pages.dart' show ViewsLocalizations;
import 'package:send_pages/send_pages.dart' show SendLocalizations;
import 'package:ark_pages/ark_pages.dart' show ArkFallbackDelegate;
import 'package:coins_pages/coins_pages.dart' show CoinsLocalizations;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;
import 'package:backups/backups.dart';
import 'package:access/setup.dart' show AccessLocalizations;
import 'package:wallet_import_pages/wallet_import_pages.dart'
    show ImportLocalizations;
import 'package:address_view_pages/address_view_pages.dart'
    show AddressViewLocalizations;
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:bitcoin_price_pages/bitcoin_price_pages.dart'
    show BitcoinPriceLocalizations;
import 'package:announcements/announcements.dart'
    show AnnouncementsLocalizations;
import 'package:label_editor_pages/label_editor_pages.dart'
    show LabelEditorLocalizations;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeLocalizations;
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:signers_pages/signers_pages.dart' show SignersLocalizations;
import 'package:silent_pages/silent_pages.dart' show SilentLocalizations;
import 'package:bb_mobile/generated/l10n/localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mnemonic_entry/mnemonic_entry.dart';
import 'package:onboarding/onboarding.dart';
import 'package:scanning_pages/scanning_pages.dart' show ScanningLocalizations;
import 'package:settings_pages/settings_pages.dart' show SettingsLocalizations;

export 'package:bb_mobile/generated/l10n/localization.dart'
    show AppLocalizations, lookupAppLocalizations;

// Flutter's generated delegate list still names the SDK design libraries.
// Keep the app on the standalone delegates across automatic regeneration.
const appLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  FeesLocalizations.delegate,
  OverviewLocalizations.delegate,
  ViewsLocalizations.delegate,
  TransactionsLocalizations.delegate,
  AccessLocalizations.delegate,
  ImportLocalizations.delegate,
  AddressViewLocalizations.delegate,
  SendLocalizations.delegate,
  CoinsLocalizations.delegate,
  ArkFallbackDelegate(),
  BackupsFeature.localizationsDelegate,
  ReceiveLocalizations.delegate,
  AnnouncementsLocalizations.delegate,
  BitcoinPriceLocalizations.delegate,
  ExchangeLocalizations.delegate,
  SignersLocalizations.delegate,
  SilentLocalizations.delegate,
  LabelEditorLocalizations.delegate,
  ScanningLocalizations.delegate,
  MnemonicEntryLocalizations.delegate,
  OnboardingLocalizations.delegate,
  SettingsLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
  bullUiLocalizationsDelegate,
];
