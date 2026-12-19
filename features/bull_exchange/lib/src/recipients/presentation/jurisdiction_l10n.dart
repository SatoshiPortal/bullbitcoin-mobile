import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart' show BuildContext;

extension JurisdictionL10n on Jurisdiction {
  /// The country with its flag, as the pickers and filters show it.
  String label(BuildContext context) => switch (this) {
    Jurisdiction.canada => context.loc.recipientsJurisdictionCanada,
    Jurisdiction.europe => context.loc.recipientsJurisdictionEurope,
    Jurisdiction.mexico => context.loc.recipientsJurisdictionMexico,
    Jurisdiction.costaRica => context.loc.recipientsJurisdictionCostaRica,
    Jurisdiction.argentina => context.loc.recipientsJurisdictionArgentina,
    Jurisdiction.colombia => context.loc.recipientsJurisdictionColombia,
  };

  /// The short name a filter chip shows: Europe is the SEPA zone.
  String filterLabel(BuildContext context) => switch (this) {
    Jurisdiction.europe => '$flag SEPA',
    _ => label(context),
  };

  /// The flag alone, leading a recipient row.
  String get flag => switch (this) {
    Jurisdiction.canada => '🇨🇦',
    Jurisdiction.europe => '🇪🇺',
    Jurisdiction.mexico => '🇲🇽',
    Jurisdiction.costaRica => '🇨🇷',
    Jurisdiction.argentina => '🇦🇷',
    Jurisdiction.colombia => '🇨🇴',
  };
}
