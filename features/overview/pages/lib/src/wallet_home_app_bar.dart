import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/overview_localizations.dart';

class WalletHomeAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String? settingsTooltip;
  final String supportTooltip;
  final VoidCallback onOpenSettings;
  final ({String label, VoidCallback onActivated})? logoActivation;
  final ValueChanged<int>? onLogoRemainingTaps;
  final String? networkBadge;

  /// Shown on the support button; nothing at zero.
  final int unreadSupportMessages;

  const WalletHomeAppBar({
    super.key,
    this.settingsTooltip,
    required this.supportTooltip,
    required this.onOpenSettings,
    this.logoActivation,
    this.onLogoRemainingTaps,
    this.networkBadge,
    this.unreadSupportMessages = 0,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    const mark = SizedBox.square(
      dimension: BullSpacing.xxl,
      child: Center(
        child: Image(image: BullBrandAssets.mark, width: 40, height: 40),
      ),
    );
    final activation = logoActivation;
    final logo = activation == null
        ? mark
        : BullSevenTapAction(
            label: activation.label,
            onActivated: activation.onActivated,
            onRemainingTaps: onLogoRemainingTaps,
            child: mark,
          );
    final badge = networkBadge;
    return AppBar(
      backgroundColor: context.bull.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      automaticallyImplyLeading: false,
      centerTitle: false,
      titleSpacing: 16,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          logo,
          if (badge != null && badge.isNotEmpty) ...[
            const Gap(6),
            BullNetworkBadge(label: badge),
          ],
        ],
      ),
      actionsPadding: const EdgeInsets.only(right: 8),
      actions: [
        SizedBox.square(
          dimension: BullSizes.touchTarget,
          child: BullSupportButton.icon(
            label: supportTooltip,
            unreadCount: unreadSupportMessages,
          ),
        ),
        IconButton(
          tooltip:
              settingsTooltip ??
              OverviewLocalizations.of(context).settingsScreenTitle,
          onPressed: onOpenSettings,
          iconSize: 24,
          color: colors.onPrimary,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(BullSizes.touchTarget),
            padding: const EdgeInsets.all(12),
          ),
          icon: const BullIcon(BullIcons.settings),
        ),
      ],
    );
  }
}
