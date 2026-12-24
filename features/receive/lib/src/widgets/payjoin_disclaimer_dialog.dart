import '../receive_localizations.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:settings_pages/settings_pages.dart'
    show PayjoinDisclaimerContent;

/// Passive Payjoin privacy disclosure shared by settings and receive.
abstract final class PayjoinDisclaimerDialog {
  static Future<bool> show(BuildContext context) async {
    final accepted = await PayjoinDisclaimerContent.show(
      context: context,
      title: context.loc.settingsPayjoinDisclaimerTitle,
      privacyGainExplanation: context.loc.settingsPayjoinPrivacyGainExplanation,
      directoryLeakExplanation:
          context.loc.settingsPayjoinV1DirectoryLeakExplanation,
      okLabel: context.loc.okButton,
      onAccept: (dialogContext) => Navigator.of(dialogContext).pop(true),
    );
    return accepted ?? false;
  }
}
