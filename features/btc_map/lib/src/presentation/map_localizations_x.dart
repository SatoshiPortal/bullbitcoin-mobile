import 'package:bull_ui/bull_ui.dart' show BuildContext;

import 'package:btc_map_pages/btc_map_pages.dart';

extension MapLocalizationsX on BuildContext {
  BtcMapLocalizations get btcMapLoc => BtcMapLocalizations.of(this);
}
