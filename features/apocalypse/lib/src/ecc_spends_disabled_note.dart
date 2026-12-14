import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/apocalypse_localizations.dart';
import 'apocalypse_home_badge_builder.dart';

/// Outlined note card with an atom icon, [title], and [body].
class ApocalypseNote extends StatelessWidget {
  final String title;
  final String body;

  const ApocalypseNote({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(
          vertical: BullSpacing.sm,
          horizontal: 14,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(color: colors.outline),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ApocalypseAtomIcon(size: 18, color: colors.primary),
            const Gap(BullSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  const Gap(BullSpacing.xxs),
                  Text(
                    body,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Outlined note explaining that ECC spends are disabled during apocalypse mode.
class EccSpendsDisabledNote extends StatelessWidget {
  const EccSpendsDisabledNote({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = ApocalypseLocalizations.of(context);
    return ApocalypseNote(
      title: loc.eccSpendsDisabledTitle,
      body: loc.eccSpendsDisabledBody,
    );
  }
}
