import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

/// Honest entry while the host has no configured native module.
class ArkUnavailableView extends StatelessWidget {
  const ArkUnavailableView({super.key});

  @override
  Widget build(BuildContext context) {
    return ArkUnavailablePage(
      onBack: Navigator.canPop(context) ? () => Navigator.pop(context) : null,
    );
  }
}
