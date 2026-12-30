import 'package:material_ui/material_ui.dart';

import '../layout/gap.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';

/// A tappable notice on the home screen about something in progress: an
/// icon, the headline (an amount, typically) and one line holding a short
/// status and an optional detail after it. It shares the wallet card's
/// padding and two text lines, so it is never taller than one.
class BullHomeNotice extends StatelessWidget {
  const BullHomeNotice({
    super.key,
    required this.icon,
    required this.headline,
    required this.status,
    this.detail,
    this.onTap,
  });

  final IconData icon;
  final Widget headline;
  final String status;
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final radius = BorderRadius.circular(context.bullShapes.card);
    return Semantics(
      button: onTap != null,
      child: Material(
        elevation: 0,
        color: colors.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: colors.cardBorder),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: BullSizes.homeCard),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 10, 14),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.border),
                      borderRadius: BorderRadius.circular(
                        context.bullShapes.card,
                      ),
                    ),
                    child: Icon(icon, color: colors.onSurface, size: 20),
                  ),
                  const Gap(12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DefaultTextStyle.merge(
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          child: headline,
                        ),
                        const Gap(2),
                        Text.rich(
                          TextSpan(
                            text: status,
                            style: TextStyle(color: colors.onSurface),
                            children: [
                              if (detail case final detail?)
                                TextSpan(
                                  text: ' · $detail',
                                  style: TextStyle(color: colors.textMuted),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.bullType.caption,
                        ),
                      ],
                    ),
                  ),
                  const Gap(6),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: colors.onSurfaceVariant,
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
