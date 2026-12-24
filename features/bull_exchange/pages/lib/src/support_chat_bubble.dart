import 'package:bull_ui/bull_ui.dart'
    show BullShapesX, BullSpacing, BullThemeX, BullTypographyX, Gap;
import 'package:material_ui/material_ui.dart';

/// Chat bubble colours (prototype `.bub`): the user's messages
/// are ink blocks, support replies are cards with a hairline.
final class SupportChatBubbleColors {
  final Color background;
  final Color foreground;
  final Color? border;

  const SupportChatBubbleColors._({
    required this.background,
    required this.foreground,
    this.border,
  });

  factory SupportChatBubbleColors.of(
    BuildContext context, {
    required bool isUser,
  }) {
    final colors = context.bull;
    if (!isUser) {
      return SupportChatBubbleColors._(
        background: colors.surfaceBright,
        foreground: colors.text,
        border: colors.outlineVariant,
      );
    }
    // Ink on paper in light mode; in dark mode a raised grey block keeps the
    // user's side apart from the white support cards.
    return Theme.of(context).brightness == Brightness.dark
        ? SupportChatBubbleColors._(
            background: colors.surfaceContainerHighest,
            foreground: colors.text,
          )
        : SupportChatBubbleColors._(
            background: colors.secondary,
            foreground: colors.onSecondary,
          );
  }

  BoxDecoration decoration(BuildContext context) => BoxDecoration(
    color: background,
    borderRadius: BorderRadius.circular(context.bullShapes.card),
    border: switch (border) {
      final color? => Border.all(color: color),
      null => null,
    },
  );
}

/// One message of the support thread, aligned to its sender's side.
class SupportChatBubble extends StatelessWidget {
  const SupportChatBubble({
    super.key,
    required this.isUser,
    this.sender,
    this.text,
    this.attachments = const [],
    this.footer,
  });

  final bool isUser;

  /// Bold first line of a support reply (prototype: "Bull Bitcoin").
  final String? sender;
  final String? text;
  final List<Widget> attachments;

  /// The time, or the delivery mark of a message sent from this screen.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final colors = SupportChatBubbleColors.of(context, isUser: isUser);
    final body = context.bullType.body.copyWith(color: colors.foreground);
    final text = this.text;
    final hasText = text != null && text.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: BullSpacing.xs + 2),
      child: Align(
        alignment: isUser
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: 0.78,
          alignment: isUser
              ? AlignmentDirectional.centerEnd
              : AlignmentDirectional.centerStart,
          child: Align(
            alignment: isUser
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: BullSpacing.sm,
                vertical: 10,
              ),
              decoration: colors.decoration(context),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: colors.foreground),
                child: IconTheme.merge(
                  data: IconThemeData(color: colors.foreground),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (sender case final sender?)
                        Text(
                          sender,
                          style: body.copyWith(fontWeight: FontWeight.w700),
                        ),
                      if (hasText) Text(text, style: body),
                      ...attachments,
                      if (footer case final footer?) ...[
                        const Gap(BullSpacing.xxs),
                        DefaultTextStyle.merge(
                          style: context.bullType.caption.copyWith(
                            color: colors.foreground.withValues(alpha: 0.6),
                          ),
                          child: IconTheme.merge(
                            data: IconThemeData(
                              size: 14,
                              color: colors.foreground.withValues(alpha: 0.6),
                            ),
                            child: footer,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An attachment inside a bubble (prototype `.errchip`): a small tinted chip
/// with the file's icon and name. When [onTap] is set the chip keeps a 48 dp
/// hit area around its compact look, also while [enabled] is false, so a chip
/// that is busy opening keeps its size and stays a (disabled) button.
class SupportChatAttachmentChip extends StatelessWidget {
  const SupportChatAttachmentChip({
    super.key,
    required this.icon,
    required this.label,
    required this.isUser,
    this.onTap,
    this.enabled = true,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final bool isUser;
  final VoidCallback? onTap;

  /// Whether [onTap] can run now. Ignored without [onTap].
  final bool enabled;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = SupportChatBubbleColors.of(context, isUser: isUser);
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: colors.foreground.withValues(alpha: isUser ? 0.13 : 0.06),
        borderRadius: BorderRadius.circular(context.bullShapes.badge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: colors.foreground),
          const Gap(6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.bullType.caption.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.foreground,
              ),
            ),
          ),
          if (trailing case final trailing?) ...[
            const Gap(6),
            IconTheme.merge(
              data: IconThemeData(size: 14, color: colors.foreground),
              child: trailing,
            ),
          ],
        ],
      ),
    );
    final onTap = this.onTap;
    if (onTap == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(
          label: label,
          child: ExcludeSemantics(child: chip),
        ),
      );
    }
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      onTap: enabled ? onTap : null,
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            child: chip,
          ),
        ),
      ),
    );
  }
}
