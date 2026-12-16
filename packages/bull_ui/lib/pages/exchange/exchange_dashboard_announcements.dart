import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullText,
        BullInlineIconButton,
        BullShapesX,
        BullSpacing,
        BullThemeX,
        Gap,
        BullTypographyX;

typedef ExchangeDashboardAnnouncement = ({
  String title,
  String description,
  VoidCallback onTap,
});

final class ExchangeDashboardAnnouncements extends StatelessWidget {
  final List<ExchangeDashboardAnnouncement> announcements;

  const ExchangeDashboardAnnouncements({
    required this.announcements,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (announcements.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final announcement in announcements)
          _AnnouncementItem(announcement: announcement),
      ],
    );
  }
}

class _AnnouncementItem extends StatelessWidget {
  const _AnnouncementItem({required this.announcement});

  final ExchangeDashboardAnnouncement announcement;

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final colors = context.bull;

    return Semantics(
      button: true,
      label: '${announcement.title}\n${announcement.description}',
      onTap: announcement.onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: announcement.onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDarkMode ? colors.surface : colors.secondary,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            border: isDarkMode
                ? Border.all(color: colors.outline.withValues(alpha: 0.3))
                : null,
          ),
          child: Row(
            children: [
              Icon(
                Icons.info_outline,
                color: isDarkMode ? colors.onSurface : colors.onSecondary,
                size: 32,
              ),
              const Gap(16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BullText(
                      announcement.title,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                      color: isDarkMode ? colors.onSurface : colors.onSecondary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const Gap(4),
                    BullText(
                      announcement.description,
                      style: context.bullType.label.copyWith(
                        fontWeight: FontWeight.w400,
                      ),
                      color: isDarkMode
                          ? colors.onSurface.withValues(alpha: 0.7)
                          : colors.onSecondary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final class ExchangeDashboardAnnouncementSheet extends StatelessWidget {
  final String title;
  final String description;
  final String closeTooltip;
  final VoidCallback onClose;

  const ExchangeDashboardAnnouncementSheet({
    required this.title,
    required this.description,
    required this.closeTooltip,
    required this.onClose,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                left: BullSpacing.lg,
                top: BullSpacing.lg,
                right: BullSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    Icons.info_outline,
                    color: context.bull.onSurface,
                    size: 24,
                  ),
                  const Gap(12),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: BullText(
                        title,
                        style: context.bullType.title.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  BullInlineIconButton(
                    onPressed: onClose,
                    tooltip: closeTooltip,
                    icon: Icon(
                      Icons.close,
                      color: context.bull.onSurface,
                      size: 24,
                    ),
                  ),
                ],
              ),
            ),
            const Gap(16),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: BullText(
                  description,
                  style: context.bullType.body.copyWith(
                    color: context.bull.onSurface.withValues(alpha: 0.8),
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
