import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

import '../presentation/ark_l10n.dart';

/// Honest entry while the host has no configured native module.
class ArkUnavailableScreen extends StatelessWidget {
  const ArkUnavailableScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    return ArkUnavailablePage(
      data: ArkUnavailableData(
        title: l10n.title,
        message: l10n.nativeUnavailable,
      ),
      onBack: Navigator.canPop(context) ? () => Navigator.pop(context) : null,
    );
  }
}
