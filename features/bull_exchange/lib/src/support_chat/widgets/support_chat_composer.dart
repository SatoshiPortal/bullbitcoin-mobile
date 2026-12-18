import 'package:bull_ui/bull_ui.dart'
    show
        BullGlyph,
        BullGlyphShape,
        BullSizes,
        BullSpacing,
        BullThemeX,
        BullTypographyX;
import 'package:material_ui/material_ui.dart';

/// Field Manual chat composer (prototype `.composer`): attach, the message
/// field and a red send button on a paper bar under a hairline.
class SupportChatComposer extends StatelessWidget {
  const SupportChatComposer({
    super.key,
    required this.field,
    required this.attachTooltip,
    required this.sendTooltip,
    this.onAttach,
    this.onSend,
    this.above = const [],
  });

  final Widget field;
  final String attachTooltip;
  final String sendTooltip;
  final VoidCallback? onAttach;
  final VoidCallback? onSend;

  /// Shown above the input row: a problem line, pending attachments.
  final List<Widget> above;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final tapTarget = IconButton.styleFrom(
      minimumSize: const Size.square(BullSizes.touchTarget),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.background,
        border: Border(
          top: BorderSide(
            color: colors.outlineVariant,
            width: BullSizes.borderHairline,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.xxs,
            BullSpacing.xs,
            BullSpacing.xxs,
            BullSpacing.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...above,
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    icon: const BullGlyph(BullGlyphShape.plus),
                    tooltip: attachTooltip,
                    color: colors.text,
                    disabledColor: colors.textMuted,
                    style: tapTarget,
                    onPressed: onAttach,
                  ),
                  Expanded(child: field),
                  IconButton(
                    icon: const Icon(Icons.send_outlined, size: 22),
                    tooltip: sendTooltip,
                    color: colors.primaryText,
                    disabledColor: colors.textMuted,
                    style: tapTarget,
                    onPressed: onSend,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The problem line shown above the composer's input row.
class SupportChatComposerProblem extends StatelessWidget {
  const SupportChatComposerProblem(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      BullSpacing.sm,
      0,
      BullSpacing.sm,
      BullSpacing.xs,
    ),
    child: Text(
      message,
      style: context.bullType.caption.copyWith(color: context.bull.error),
    ),
  );
}
