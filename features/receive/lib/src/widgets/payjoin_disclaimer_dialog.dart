import '../receive_localizations.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

/// Passive Payjoin privacy disclosure shared by settings and receive.
abstract final class PayjoinDisclaimerDialog {
  static Future<bool> show(BuildContext context) async {
    final accepted = await BullDialog.show<bool>(
      context: context,
      isDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: PayjoinDisclaimerContent(
          title: context.loc.settingsPayjoinDisclaimerTitle,
          privacyGainExplanation:
              context.loc.settingsPayjoinPrivacyGainExplanation,
          directoryLeakExplanation:
              context.loc.settingsPayjoinV1DirectoryLeakExplanation,
          okLabel: context.loc.okButton,
          onAccept: () => Navigator.of(dialogContext).pop(true),
        ),
      ),
    );
    return accepted ?? false;
  }
}
