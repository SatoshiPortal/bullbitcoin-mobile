import 'package:bull_ui/src/buttons/bull_button.dart';
import 'package:bull_ui/src/layout/gap.dart';
import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The paired receive/send row pinned to the bottom of a wallet screen.
/// Labels and actions come from the caller so each feature keeps its own
/// routing out of here.
class BullReceiveSendButtons extends StatelessWidget {
  const BullReceiveSendButtons({
    super.key,
    required this.receiveLabel,
    required this.sendLabel,
    required this.onReceive,
    required this.onSend,
    this.receiveEnabled = true,
    this.sendIcon = Icons.crop_free,
  });

  final String receiveLabel;
  final String sendLabel;
  final VoidCallback onReceive;
  final VoidCallback? onSend;
  final bool receiveEnabled;
  final IconData sendIcon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ActionButton(
            iconData: Icons.arrow_downward,
            label: receiveLabel,
            onPressed: receiveEnabled ? onReceive : null,
          ),
        ),
        const Gap(BullSpacing.xxs),
        Expanded(
          child: _ActionButton(
            iconData: sendIcon,
            label: sendLabel,
            onPressed: onSend,
          ),
        ),
      ],
    );
  }
}

/// A main wallet action, filled with the theme's action button colours.
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.iconData,
    required this.label,
    required this.onPressed,
  });

  final IconData iconData;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return BullButton.big(
      iconData: iconData,
      label: label,
      iconFirst: true,
      onPressed: onPressed ?? () {},
      disabled: onPressed == null,
      bgColor: colors.actionButton,
      textColor: colors.onActionButton,
    );
  }
}
