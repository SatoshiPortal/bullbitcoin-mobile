import 'dart:ui' show Clip, Offset;

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show BoxShadow;

/// The Bitcoin wallet's entry to the Coins page.
class CoinsEntryCard extends StatelessWidget {
  const CoinsEntryCard({
    super.key,
    required this.label,
    required this.subtitle,
    required this.onOpen,
  });

  final String label;
  final Widget? subtitle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(context.bullShapes.card);
    final subtitle = this.subtitle;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: context.appColors.scrim,
              offset: const Offset(0, 1),
              blurRadius: 3,
            ),
          ],
        ),
        child: BullBorderedTile(
          backgroundColor: context.appColors.cardBackground,
          padding: EdgeInsets.zero,
          onTap: onOpen,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: radius),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 4, color: context.appColors.bitcoinOrange),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          BullIcon(
                            BullIcons.accountTree,
                            size: 24,
                            color: context.appColors.bitcoinOrange,
                          ),
                          const Gap(12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                BullText(
                                  label,
                                  style: context.bullType.body
                                      .copyWith(fontWeight: FontWeight.w500)
                                      .copyWith(fontWeight: FontWeight.w600),
                                ),
                                if (subtitle != null) ...[
                                  const Gap(2),
                                  subtitle,
                                ],
                              ],
                            ),
                          ),
                          BullIcon(
                            BullIcons.chevronRight,
                            size: 22,
                            color: context.appColors.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
