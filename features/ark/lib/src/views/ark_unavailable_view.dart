import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show ArkUnavailableData, ArkUnavailablePage;

import '../presentation/ark_l10n.dart';

/// Honest entry while the host has no configured native module.
class ArkUnavailableView extends StatelessWidget {
  const ArkUnavailableView({super.key});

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
