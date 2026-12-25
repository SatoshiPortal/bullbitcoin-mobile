import 'package:flutter/widgets.dart';

import 'package:signers_pages/signers_pages.dart' show SignersLocalizations;

extension SignersLocalizationX on BuildContext {
  SignersLocalizations get loc => SignersLocalizations.of(this);
}
