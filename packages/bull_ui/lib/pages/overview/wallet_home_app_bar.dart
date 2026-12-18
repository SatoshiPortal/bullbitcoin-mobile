import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class WalletHomeAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String settingsTooltip;
  final VoidCallback onOpenSettings;
  final ({String label, VoidCallback onActivated})? logoActivation;
  final ValueChanged<int>? onLogoRemainingTaps;

  const WalletHomeAppBar({
    super.key,
    required this.settingsTooltip,
    required this.onOpenSettings,
    this.logoActivation,
    this.onLogoRemainingTaps,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    const title = SizedBox.square(
      dimension: BullSpacing.xxl,
      child: Center(
        child: Image(image: BullBrandAssets.mark, width: 40, height: 40),
      ),
    );
    final activation = logoActivation;
    return AppBar(
      backgroundColor: context.appColors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      automaticallyImplyLeading: false,
      centerTitle: true,
      title: activation == null
          ? title
          : BullSevenTapAction(
              label: activation.label,
              onActivated: activation.onActivated,
              onRemainingTaps: onLogoRemainingTaps,
              child: title,
            ),
      actionsPadding: const EdgeInsets.only(right: 8),
      actions: [
        IconButton(
          tooltip: settingsTooltip,
          onPressed: onOpenSettings,
          icon: Image(
            image: BullBrandAssets.settings,
            width: 32,
            height: 32,
            color: context.bull.onPrimary,
          ),
        ),
      ],
    );
  }
}
