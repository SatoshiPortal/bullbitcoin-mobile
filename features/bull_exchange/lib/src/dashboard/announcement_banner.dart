import '../exchange_l10n.dart';

import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullText,
        BullBottomSheet,
        BullInlineIconButton,
        BullNotice,
        BullNoticeTone,
        BullSpacing,
        Gap,
        BullTypographyX;

class AnnouncementBanner extends StatelessWidget {
  const AnnouncementBanner({required this.announcements, super.key});
  final List<Announcement> announcements;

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

  final Announcement announcement;

  // Prototype `ex-dash` `.notice`: the ink block, opening the full text.
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: BullSpacing.sm),
    child: BullNotice(
      tone: BullNoticeTone.ink,
      icon: Icons.info_outline,
      title: announcement.title,
      body: announcement.description,
      onTap: () => _AnnouncementBottomSheet.show(context, announcement),
      actionHint: context.loc.exchangeHomeOpen,
    ),
  );
}

class _AnnouncementBottomSheet extends StatelessWidget {
  const _AnnouncementBottomSheet({required this.announcement});

  final Announcement announcement;

  static Future<void> show(BuildContext context, Announcement announcement) {
    return BullBottomSheet.show<void>(
      context: context,
      child: _AnnouncementBottomSheet(announcement: announcement),
    );
  }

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
                    color: context.appColors.onSurface,
                    size: 24,
                  ),
                  const Gap(12),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: BullText(
                        announcement.title,
                        style: context.bullType.title.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  BullInlineIconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: Icon(
                      Icons.close,
                      color: context.appColors.onSurface,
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
                  announcement.description,
                  style: context.bullType.body.copyWith(
                    color: context.appColors.onSurface.withValues(alpha: 0.8),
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
