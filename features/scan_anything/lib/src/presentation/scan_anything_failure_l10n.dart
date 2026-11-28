import 'package:flutter/widgets.dart';

import '../domain/scan_anything_failure.dart';
import 'scan_anything_l10n.dart';

extension ScanAnythingFailureL10n on ScanAnythingFailure {
  String toTranslated(BuildContext context) => switch (this) {
    ScanAnythingEmptyInputFailure() => context.scanLoc.scanFailureEmpty,
    ScanAnythingUnrecognizedFailure() =>
      context.scanLoc.scanFailureUnrecognized,
    ScanAnythingMultipartFailure() => context.scanLoc.scanFailureMultipart,
    ScanAnythingExplorerFailure() => context.scanLoc.scanFailureExplorer,
    ScanAnythingUnexpectedFailure() => context.scanLoc.oopsSomethingWentWrong,
  };
}
