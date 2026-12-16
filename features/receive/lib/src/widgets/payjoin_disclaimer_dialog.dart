import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

import '../receive_localizations.dart';

/// Resolves the privacy disclosure shared by settings and receive.
abstract final class PayjoinDisclaimerDialog {
  static Future<bool> show(BuildContext context) =>
      ReceivePayjoinDisclaimer.show(
        context,
        builder: (dialogContext) {
          final loc = dialogContext.loc;
          return ReceivePayjoinDisclaimer(
            title: loc.settingsPayjoinDisclaimerTitle,
            privacyExplanation: loc.settingsPayjoinPrivacyGainExplanation,
            directoryExplanation: loc.settingsPayjoinV1DirectoryLeakExplanation,
            acceptLabel: loc.okButton,
            onAccept: () => Navigator.of(dialogContext).pop(true),
          );
        },
      );
}
