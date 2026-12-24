import 'package:flutter/widgets.dart';
import 'package:logs_pages/logs_pages.dart';

import '../domain/logs_failure.dart';

extension LogsFailureL10n on LogsFailure {
  String toTranslated(BuildContext context) =>
      LogsLocalizations.of(context).oopsSomethingWentWrong;
}
