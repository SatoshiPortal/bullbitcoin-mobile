import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show WidgetBuilder;

class ReceiveAdvancedSettingsTile extends StatelessWidget {
  final String label;
  final String summary;
  final VoidCallback onPressed;

  const ReceiveAdvancedSettingsTile({
    super.key,
    required this.label,
    required this.summary,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => BullSettingsEntryTile(
    label: label,
    summary: summary,
    onPressed: onPressed,
  );
}

class ReceiveAdvancedSettingsSheet extends StatelessWidget {
  static Future<void> show(BuildContext context, {required Widget child}) =>
      BullBottomSheet.show<void>(
        context: context,
        avoidKeyboard: true,
        child: child,
      );

  final String title;
  final VoidCallback onClose;
  final Widget? wallet;
  final String messageLabel;
  final String messageHint;
  final TextEditingController message;
  final FocusNode messageFocus;
  final bool messageReadOnly;
  final String? messageError;
  final ValueChanged<String> onMessageChanged;
  final Iterable<String> suggestions;
  final Widget? payjoin;
  final Widget? newAddress;
  final Widget? verification;

  const ReceiveAdvancedSettingsSheet({
    super.key,
    required this.title,
    required this.onClose,
    this.wallet,
    required this.messageLabel,
    required this.messageHint,
    required this.message,
    required this.messageFocus,
    required this.messageReadOnly,
    this.messageError,
    required this.onMessageChanged,
    required this.suggestions,
    this.payjoin,
    this.newAddress,
    this.verification,
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTopBar(title: title, onAction: onClose),
        if (wallet case final slot?) ...[slot, const Gap(16)],
        _ReceiveSettingsHeading(
          icon: BullIcons.chatBubbleOutline,
          title: messageLabel,
        ),
        BullInputText(
          controller: message,
          focusNode: messageFocus,
          value: message.text,
          onChanged: onMessageChanged,
          maxLines: 1,
          disabled: messageReadOnly,
          hint: messageHint,
        ),
        if (messageError case final error?)
          Text(
            error,
            style: context.bullType.label.copyWith(
              color: context.appColors.error,
            ),
          ),
        if (!messageReadOnly)
          Wrap(
            spacing: 8,
            children: [
              for (final suggestion in suggestions)
                BullInlineTextButton(
                  child: Text(suggestion),
                  onPressed: () {
                    message.text = suggestion;
                    onMessageChanged(suggestion);
                  },
                ),
            ],
          ),
        const Gap(12),
        ?payjoin,
        ?newAddress,
        ?verification,
      ],
    ),
  );
}

class ReceiveWalletChoice extends StatelessWidget {
  final String title;
  final String? label;
  final bool signsLocally;
  final VoidCallback onPick;

  const ReceiveWalletChoice({
    super.key,
    required this.title,
    required this.label,
    required this.signsLocally,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _ReceiveSettingsHeading(
        icon: BullIcons.accountBalanceWallet,
        title: title,
      ),
      if (label case final walletLabel?)
        BullBorderedTile(
          padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
          backgroundColor: context.appColors.surface,
          onTap: onPick,
          child: Row(
            children: [
              Container(
                width: 4,
                height: 48,
                color: signsLocally
                    ? context.appColors.onTertiary
                    : context.appColors.secondary,
              ),
              const Gap(12),
              Expanded(child: Text(walletLabel, style: context.bullType.body)),
              const Gap(8),
              BullFieldAction(
                label: title,
                icon: BullIcons.expandMore,
                onPressed: onPick,
              ),
            ],
          ),
        ),
    ],
  );
}

class _ReceiveSettingsHeading extends StatelessWidget {
  final IconData icon;
  final String title;

  const _ReceiveSettingsHeading({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        BullIcon(icon),
        const Gap(16),
        Text(
          title,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
      ],
    ),
  );
}

class ReceiveNewAddressTile extends StatelessWidget {
  final String title;
  final String address;
  final VoidCallback onTap;

  const ReceiveNewAddressTile({
    super.key,
    required this.title,
    required this.address,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: BullIcons.sync,
    contentPadding: EdgeInsets.zero,
    title: title,
    trailing: const SizedBox.shrink(),
    subtitle: address,
    onTap: onTap,
  );
}

class ReceivePayjoinTile extends StatelessWidget {
  final double topGap;
  final String title;
  final String subtitle;
  final String? longPressHint;
  final VoidCallback? onLongPress;
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  const ReceivePayjoinTile({
    super.key,
    required this.topGap,
    required this.title,
    required this.subtitle,
    this.longPressHint,
    this.onLongPress,
    required this.enabled,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: topGap),
    child: Semantics(
      onLongPressHint: onLongPress == null ? null : longPressHint,
      child: BullSettingsEntryItem(
        icon: BullIcons.privacy,
        contentPadding: EdgeInsets.zero,
        title: title,
        subtitle: subtitle,
        onLongPress: onLongPress,
        trailing: SizedBox(
          width: 52,
          height: 48,
          child: BullSwitch(value: enabled, onChanged: onChanged),
        ),
      ),
    ),
  );
}

class ReceivePayjoinDisclaimer extends StatelessWidget {
  static Future<bool> show(
    BuildContext context, {
    required WidgetBuilder builder,
  }) async {
    final accepted = await BullDialog.show<bool>(
      context: context,
      isDismissible: false,
      builder: (dialogContext) =>
          PopScope(canPop: false, child: builder(dialogContext)),
    );
    return accepted ?? false;
  }

  final String title;
  final String privacyExplanation;
  final String directoryExplanation;
  final String acceptLabel;
  final VoidCallback onAccept;

  const ReceivePayjoinDisclaimer({
    super.key,
    required this.title,
    required this.privacyExplanation,
    required this.directoryExplanation,
    required this.acceptLabel,
    required this.onAccept,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final textTheme = context.bullType;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: textTheme.body
              .copyWith(fontWeight: FontWeight.w500)
              .copyWith(color: colors.text),
        ),
        const Gap(8),
        Text(
          privacyExplanation,
          style: textTheme.body.copyWith(color: colors.onSurfaceVariant),
        ),
        const Gap(12),
        Text(
          directoryExplanation,
          style: textTheme.body.copyWith(color: colors.onSurfaceVariant),
        ),
        const Gap(20),
        BullButton.primary(
          size: BullButtonSize.small,
          label: acceptLabel,
          onPressed: onAccept,
        ),
      ],
    );
  }
}
