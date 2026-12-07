import 'package:material_ui/material_ui.dart';

import 'bull_action_bar.dart';
import '../theme/bull_icon.dart';

/// Status | Details: switches between the two views of a payment. The shown
/// view's button is primary. Labels are supplied by the owner.
class BullPaymentViewSwitch extends StatelessWidget {
  final bool showingStatus;
  final String statusLabel;
  final String detailsLabel;

  /// Accessible name of the group of two buttons.
  final String semanticsLabel;
  final VoidCallback onStatus;
  final VoidCallback onDetails;

  const BullPaymentViewSwitch({
    super.key,
    required this.showingStatus,
    required this.statusLabel,
    required this.detailsLabel,
    required this.semanticsLabel,
    required this.onStatus,
    required this.onDetails,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticsLabel,
      child: BullActionButtons(
        items: [
          BullActionBarItem(
            label: statusLabel,
            icon: BullIcons.showChart,
            selected: showingStatus,
            onPressed: onStatus,
          ),
          BullActionBarItem(
            label: detailsLabel,
            icon: BullIcons.receiptLong,
            selected: !showingStatus,
            onPressed: onDetails,
          ),
        ],
      ),
    );
  }
}

/// The two views of a payment above one fixed [switcher] strip: the switch
/// sits at the same place whichever view is shown. The strip is a
/// [BullActionBarSurface]: OLED black and dark on the Status view, the theme
/// background on Details. The strip takes the
/// bottom safe area, so the views lay out without it. With no [switcher],
/// [views] fills the space alone.
class BullPaymentViews extends StatelessWidget {
  final bool showingStatus;
  final Widget views;
  final Widget? switcher;

  const BullPaymentViews({
    super.key,
    required this.showingStatus,
    required this.views,
    this.switcher,
  });

  @override
  Widget build(BuildContext context) {
    final switcher = this.switcher;
    if (switcher == null) return views;
    return Column(
      children: [
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: views,
          ),
        ),
        BullActionBarSurface(onScene: showingStatus, child: switcher),
      ],
    );
  }
}
