import 'package:send/setup.dart' show SendLocalizations;
import 'package:coins/setup.dart' show CoinsLocalizations;
import 'package:transactions/setup.dart' show TransactionsLocalizations;
import 'package:backups/backups.dart';
import 'package:access/setup.dart' show AccessLocalizations;
import 'package:wallet_import/wallet_import.dart' show ImportLocalizations;
import 'package:address_view/routes.dart' show AddressViewLocalizations;
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:bitcoin_price/bitcoin_price.dart'
    show BitcoinPriceLocalizations;
import 'package:announcements/announcements.dart'
    show AnnouncementsLocalizations;
import 'package:label_editor/label_editor.dart' show LabelEditorLocalizations;
import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:signers/routes.dart' show SignersLocalizations;
import 'package:silent/localizations.dart';
import 'package:bb_mobile/generated/l10n/localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mnemonic_entry/mnemonic_entry.dart';
import 'package:onboarding/onboarding.dart';
import 'package:scanning/scanning.dart';
import 'package:settings/settings.dart' show SettingsLocalizations;

export 'package:bb_mobile/generated/l10n/localization.dart'
    show AppLocalizations, lookupAppLocalizations;

// Flutter's generated delegate list still names the SDK design libraries.
// Keep the app on the standalone delegates across automatic regeneration.
const appLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  TransactionsLocalizations.delegate,
  AccessLocalizations.delegate,
  ImportLocalizations.delegate,
  AddressViewLocalizations.delegate,
  SendLocalizations.delegate,
  CoinsLocalizations.delegate,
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
