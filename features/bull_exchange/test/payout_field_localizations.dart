import 'package:address_view/routes.dart' show AddressViewLocalizations;
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeLocalizations;
import 'package:flutter/widgets.dart';
import 'package:silent/localizations.dart' show SilentLocalizations;

/// What a page with the shared destination field needs.
const payoutFieldLocalizationsDelegates = <LocalizationsDelegate<dynamic>>[
  ...ExchangeLocalizations.localizationsDelegates,
  AddressViewLocalizations.delegate,
  SilentLocalizations.delegate,
  bullUiLocalizationsDelegate,
];
