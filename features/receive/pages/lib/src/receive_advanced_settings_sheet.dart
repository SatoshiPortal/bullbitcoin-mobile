import '../generated/l10n/receive_localizations.dart' show ReceiveLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

class ReceiveAdvancedSettingsTile extends StatelessWidget {
  final String? walletLabel;
  final bool payjoinOn;
  final bool hasMessage;
  final VoidCallback onPressed;

  /// A "More options" link (prototype `r-btc-more`) instead of a settings
  /// row.
  final bool link;

  const ReceiveAdvancedSettingsTile({
    super.key,
    this.walletLabel,
    this.payjoinOn = false,
    this.hasMessage = false,
    required this.onPressed,
    required this.link,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    final label = link ? loc.receiveMoreOptions : loc.receiveAdvancedSettings;
    final summary = [
      if (walletLabel case final wallet? when wallet.isNotEmpty) wallet,
      if (payjoinOn) loc.receivePayjoinOn,
      if (hasMessage) loc.receivePrivateLabel,
    ].join(' · ');
    return link
        ? BullMoreOptionsLink(
            label: label,
            summary: summary,
            onPressed: onPressed,
          )
        : BullSettingsEntryTile(
            label: label,
            summary: summary,
            onPressed: onPressed,
          );
  }
}

/// Why the note typed for the payer is not acceptable. The page words it in
/// every locale, so the caller passes the rule that was broken, not a text.
sealed class ReceiveNoteError {
  const ReceiveNoteError();
}

/// The trimmed note holds more than [maxLength] characters.
final class ReceiveNoteTooLong extends ReceiveNoteError {
  final int maxLength;

  const ReceiveNoteTooLong({required this.maxLength});
}

/// The note holds [character], which cannot travel in a payment request.
final class ReceiveNoteForbiddenCharacter extends ReceiveNoteError {
  final String character;

  const ReceiveNoteForbiddenCharacter(this.character);
}

class ReceiveAdvancedSettingsSheet extends StatelessWidget {
  static Future<void> show(BuildContext context, {required Widget child}) =>
      BullBottomSheet.show<void>(
        context: context,
        avoidKeyboard: true,
        child: child,
      );

  final VoidCallback onClose;
  final Widget? wallet;
  final TextEditingController message;
  final FocusNode messageFocus;
  final bool messageReadOnly;
  final ReceiveNoteError? messageError;
  final ValueChanged<String> onMessageChanged;
  final ValueChanged<String>? onMessageSubmitted;
  final Iterable<String> suggestions;
  final Widget? payjoin;
  final Widget? amount;

  /// Replaces the label field: the labels, as a row that opens their editor.
  final Widget? labels;
  final Widget? newAddress;
  final Widget? verification;

  /// Drawn inside the QR page's "More options" (prototype `r-btc-more`): no
  /// title, no wallet choice and no scrolling of its own.
  final bool inline;

  const ReceiveAdvancedSettingsSheet({
    super.key,
    required this.onClose,
    this.wallet,
    required this.message,
    required this.messageFocus,
    required this.messageReadOnly,
    this.messageError,
    required this.onMessageChanged,
    this.onMessageSubmitted,
    required this.suggestions,
    this.payjoin,
    this.amount,
    this.labels,
    this.newAddress,
    this.verification,
    this.inline = false,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    final messageLabel = loc.receiveRecipientMessage;
    final messageHint = loc.receiveRecipientMessageHint;
    const gap = BullSpacing.xs;
    final dashed = inline && message.text.isEmpty;
    final input = BullInputText(
      controller: message,
      focusNode: messageFocus,
      value: message.text,
      onChanged: onMessageChanged,
      onDone: onMessageSubmitted,
      // Notes reject line breaks, so the keyboard must not offer one.
      maxLines: 1,
      disabled: messageReadOnly,
      hideBorder: dashed,
      filled: !dashed,
      label: inline ? null : messageLabel,
      hint: inline ? messageLabel : messageHint,
      rightDecoration: inline && message.text.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(right: BullSpacing.sm),
              child: Center(
                widthFactor: 1,
                child: ExcludeSemantics(
                  child: Text(
                    loc.receiveOptional,
                    style: context.bullType.caption.copyWith(
                      color: context.bull.textMuted,
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
    final fields = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!inline)
          BullTopBar(title: loc.receiveAdvancedSettings, onAction: onClose),
        if (!inline)
          if (wallet case final slot?) ...[slot, const Gap(16)],
        if (!inline && labels != null)
          _ReceiveSettingsHeading(
            icon: BullIcons.chatBubbleOutline,
            title: messageLabel,
          ),
        if (labels case final labels?)
          labels
        else if (dashed)
          BullDashedOutline(child: input)
        else
          input,
        if (messageError case final error? when labels == null)
          Text(switch (error) {
            ReceiveNoteTooLong(:final maxLength) => loc.receiveNoteErrorTooLong(
              maxLength,
            ),
            // Tabs, line breaks and the like draw nothing, so they are named.
            ReceiveNoteForbiddenCharacter(:final character)
                when character.trim().isEmpty ||
                    character.codeUnits.every(
                      (unit) => unit < 0x20 || unit == 0x7F,
                    ) =>
              loc.receiveNoteErrorForbiddenWhitespace,
            ReceiveNoteForbiddenCharacter(:final character) =>
              loc.receiveNoteErrorForbiddenCharacter(character),
          }, style: context.bullType.label.copyWith(color: context.bull.error)),
        // Earlier notes, as chips that fill the field.
        if (labels == null && !messageReadOnly && suggestions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: BullSpacing.xxs),
            child: Wrap(
              spacing: BullSpacing.xs,
              children: [
                for (final suggestion in suggestions)
                  BullSuggestionChip(
                    label: suggestion,
                    onPressed: () {
                      message.text = suggestion;
                      onMessageChanged(suggestion);
                    },
                  ),
              ],
            ),
          ),
        if (amount case final amount?) ...[const Gap(gap), amount],
        if (payjoin case final payjoin?) ...[const Gap(gap), payjoin],
        const Gap(gap),
        ?newAddress,
        ?verification,
      ],
    );
    return inline
        ? fields
        : SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: fields,
          );
  }
}

class ReceiveWalletChoice extends StatelessWidget {
  final String? label;
  final bool signsLocally;
  final VoidCallback onPick;

  const ReceiveWalletChoice({
    super.key,
    required this.label,
    required this.signsLocally,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final title = ReceiveLocalizations.of(context).receiveInto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReceiveSettingsHeading(
          icon: BullIcons.accountBalanceWallet,
          title: title,
        ),
        if (label case final walletLabel?)
          BullBorderedTile(
            padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
            backgroundColor: context.bull.surface,
            onTap: onPick,
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 48,
                  color: signsLocally
                      ? context.bull.onTertiary
                      : context.bull.secondary,
                ),
                const Gap(12),
                Expanded(
                  child: Text(walletLabel, style: context.bullType.body),
                ),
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
  final String address;
  final VoidCallback onTap;

  const ReceiveNewAddressTile({
    super.key,
    required this.address,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: BullIcons.sync,
    contentPadding: EdgeInsets.zero,
    title: ReceiveLocalizations.of(context).receiveNewAddress,
    trailing: const SizedBox.shrink(),
    subtitle: StringFormatting.truncateMiddle(address),
    onTap: () {
      onTap();
      _announceNewAddress(context);
    },
  );
}

enum ReceivePayjoinSubtitle { awaitingFunds, belowMinimum, global }

class ReceivePayjoinTile extends StatelessWidget {
  final double topGap;
  final ReceivePayjoinSubtitle subtitle;
  final VoidCallback? onLongPress;
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  const ReceivePayjoinTile({
    super.key,
    required this.topGap,
    required this.subtitle,
    this.onLongPress,
    required this.enabled,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    final subtitleText = switch (subtitle) {
      ReceivePayjoinSubtitle.awaitingFunds => loc.receivePayjoinStartsWithFunds,
      ReceivePayjoinSubtitle.belowMinimum => loc.receivePayjoinNotUsedForAmount,
      ReceivePayjoinSubtitle.global => loc.receivePayjoinAppliesGlobally,
    };
    final colors = context.bull;
    final needsFunds = subtitle == ReceivePayjoinSubtitle.awaitingFunds;
    final onChanged = needsFunds ? null : this.onChanged;
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: Semantics(
        onLongPressHint: onLongPress == null
            ? null
            : loc.receivePayjoinSettings,
        child: BullBorderedTile(
          backgroundColor: colors.cardBackground,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          onTap: needsFunds
              ? () => BullSnackBar.show(
                  context,
                  message: loc.receivePayjoinNeedsFunds,
                )
              : onChanged == null
              ? null
              : () => onChanged(!enabled),
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: BullSpacing.xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          loc.receivePayjoinQrBadge,
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          subtitleText,
                          style: context.bullType.caption.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Gap(BullSpacing.xs),
                BullSwitch(value: enabled && !needsFunds, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The wallet that receives, above the QR when there is a choice (prototype
/// `r-btc-multi`): a field that opens the wallet list.
class ReceiveWalletField extends StatelessWidget {
  final String label;
  final VoidCallback onPick;

  const ReceiveWalletField({
    super.key,
    required this.label,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final caption = ReceiveLocalizations.of(context).receiveInto;
    return Semantics(
      button: true,
      label: caption,
      value: label,
      excludeSemantics: true,
      onTap: onPick,
      child: BullBorderedTile(
        backgroundColor: colors.cardBackground,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        onTap: onPick,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Text(
                caption.toUpperCase(),
                style: context.bullType.sectionLabel.copyWith(
                  color: colors.textMuted,
                ),
              ),
              const Gap(BullSpacing.sm),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              BullIcon(BullIcons.expandMore, color: colors.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The shown address by its number and derivation path, with a New address
/// action (prototype `r-btc-more`).
class ReceiveAddressNumberRow extends StatelessWidget {
  final int? addressIndex;
  final String? path;
  final VoidCallback? onNewAddress;

  const ReceiveAddressNumberRow({
    super.key,
    required this.addressIndex,
    required this.path,
    required this.onNewAddress,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    final colors = context.bull;
    final callback = onNewAddress;
    return BullBorderedTile(
      backgroundColor: colors.cardBackground,
      padding: EdgeInsets.zero,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: BullSizes.input),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: BullSpacing.md,
                    vertical: BullSpacing.xs,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (addressIndex case final index?)
                        Text(
                          loc.receiveAddressNumber(index),
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (path case final derivation?)
                        Text(
                          derivation,
                          style: BullAddressGrid.style(
                            context,
                            compact: true,
                          ).copyWith(height: 1.4, color: colors.textMuted),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                width: BullSizes.borderHairline,
                color: colors.outlineVariant,
              ),
              Center(
                child: BullInputAction(
                  icon: BullIcons.renew,
                  tooltip: loc.receiveNewAddress,
                  onPressed: callback == null
                      ? null
                      : () {
                          callback();
                          _announceNewAddress(context);
                        },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The message that follows a new address, from the tile and the row alike.
void _announceNewAddress(BuildContext context) => BullSnackBar.show(
  context,
  message: ReceiveLocalizations.of(context).receiveNewAddress,
);

/// The private labels of the receive address, as a row that opens their
/// editor: "Private label" with "Add", and the labels as chips. They never
/// go into the payment request.
class ReceiveLabelsField extends StatelessWidget {
  final List<String> labels;
  final VoidCallback? onTap;

  const ReceiveLabelsField({
    super.key,
    required this.labels,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ReceiveLocalizations.of(context);
    return BullLabelsField(
      title: loc.receivePrivateLabel,
      actionLabel: loc.receiveLabelsAdd,
      labels: labels,
      onTap: onTap,
    );
  }
}
