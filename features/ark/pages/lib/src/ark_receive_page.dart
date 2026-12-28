import 'package:bull_ui/bull_ui.dart';
import 'package:receive_pages/receive_pages.dart';

import 'ark_l10n.dart' show arkLocalizationsOf;

/// The app's receive screen with Ark and Lightning as its networks.
class ArkReceivePage extends StatelessWidget {
  final bool lightning;
  final bool loading;
  final ValueChanged<bool> onSelect;
  final VoidCallback onBack;

  /// A `ReceiveQrPage` or `ReceiveAmountPage`.
  final Widget child;

  const ArkReceivePage({
    super.key,
    required this.lightning,
    required this.loading,
    required this.onSelect,
    required this.onBack,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return ReceiveScaffoldPage(
      onBack: onBack,
      loading: loading,
      networkSelection: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
        child: BullTabs(
          items: [loc.arkReceiveTabArk, loc.arkReceiveTabLightning],
          selected: lightning
              ? loc.arkReceiveTabLightning
              : loc.arkReceiveTabArk,
          onSelected: (label) => onSelect(label == loc.arkReceiveTabLightning),
        ),
      ),
      child: child,
    );
  }
}
