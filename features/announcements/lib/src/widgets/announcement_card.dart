import 'package:announcements/generated/l10n/announcements_localizations.dart';
import 'package:announcements/src/domain/entities/announcement.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart' show PositionedDirectional;

/// A single announcement banner: a tappable [BullInfoCard] body (fires the
/// announcement's action, or expands its text) with an explicit `×` dismiss button in the corner.
///
/// The `×` is a separate hit target from the body, so paging/tapping and
/// dismissing never conflict.
class AnnouncementCard extends StatelessWidget {
  const AnnouncementCard({
    super.key,
    required this.title,
    required this.description,
    required this.tone,
    required this.onTap,
    this.expanded,
    required this.onDismiss,
  });

  static const double titleEndInset = 28;

  final String title;
  final String description;
  final AnnouncementTone tone;
  final VoidCallback? onTap;

  /// Whether the description is shown in full; null when it does not expand.
  final bool? expanded;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    // Plain news stays in ink; only what needs attention is coloured.
    final toneColor = switch (tone) {
      AnnouncementTone.info => colors.text,
      AnnouncementTone.warning => colors.warning,
      AnnouncementTone.success => colors.success,
    };

    return Stack(
      // Fill the height handed down by the carousel, which sizes every page to
      // its tallest card: a shorter announcement then still reaches the bottom
      // of the row, keeping the page indicator attached to it.
      fit: StackFit.expand,
      children: [
        BullInfoCard(
          title: title,
          description: description,
          tagColor: toneColor,
          bgColor: colors.cardBackground,
          tile: true,
          onTap: onTap,
          expanded: expanded,
          // Keeps a long title clear of the dismiss icon.
          titleEndInset: titleEndInset,
        ),
        PositionedDirectional(
          top: 0,
          end: 0,
          child: BullInlineIconButton(
            onPressed: onDismiss,
            tooltip: AnnouncementsLocalizations.of(context)
                .announcementDismissConfirmAction,
            icon: BullIcon(
              BullIcons.close,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
