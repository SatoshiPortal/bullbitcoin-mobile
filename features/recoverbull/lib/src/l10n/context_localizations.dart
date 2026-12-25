import 'package:bull_ui/bull_ui.dart' show BuildContext;

import 'package:recoverbull_pages/recoverbull_pages.dart';

extension RecoverBullLocalizationsContext on BuildContext {
  RecoverBullLocalizations get loc => RecoverBullLocalizations.of(this);
}
