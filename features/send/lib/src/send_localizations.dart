import 'package:flutter/widgets.dart';

import 'package:send_pages/send_pages.dart';

extension SendLocalizationsContext on BuildContext {
  SendLocalizations get loc => SendLocalizations.of(this);
}
