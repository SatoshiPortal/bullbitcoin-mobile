import 'package:silent/localizations.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:send/src/send_localizations.dart';
import 'package:address_view/address_view.dart' show AddressViewer;
import 'package:address_view/payment_destination.dart'
    show FullScreenScannerView;
import 'package:send/src/payment/presentation/bloc/send_state.dart';

import '../domain/send_source.dart';
import '../presentation/send_wallet_view.dart';

import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullDropdown,
        BullFieldAction,
        BullPickerItem,
        BullInputText,
        BullPaymentDestinationInput,
        BullShapesX,
        BullSpacing,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;

class RecipientAddressFields extends StatelessWidget {
  final List<SendRecipientDraft> recipients;
  final Widget primaryField;
  final bool multipleRecipients;
  final Map<int, SendSource> internalRecipientWallets;
  final ValueChanged<int> onRemoveRecipient;
  final Future<void> Function(int id, String value) onAddressChanged;

  const RecipientAddressFields({
    super.key,
    required this.recipients,
    required this.primaryField,
    required this.onRemoveRecipient,
    required this.onAddressChanged,
    this.multipleRecipients = false,
    this.internalRecipientWallets = const {},
  });

  @override
  Widget build(BuildContext context) {
    final collapsePrimary =
        multipleRecipients && recipients.isNotEmpty && recipients.first.isValid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (collapsePrimary) ...[
          _RecipientHeader(label: context.loc.sendRecipientNumber(1)),
          _RecipientRow(recipient: recipients.first),
        ] else
          primaryField,
        for (var index = 1; index < recipients.length; index++) ...[
          const Gap(BullSpacing.md),
          // Prototype `s-multi`: each recipient under its own section label,
          // with Remove Recipient beside it.
          _RecipientHeader(
            label: context.loc.sendRecipientNumber(index + 1),
            removeLabel: context.loc.sendRemoveRecipient,
            removeText: context.loc.sendRemove,
            onRemove: () => onRemoveRecipient(recipients[index].id),
          ),
          if (recipients[index].isValid)
            _RecipientRow(
              recipient: recipients[index],
              wallet: internalRecipientWallets[recipients[index].id],
            )
          else
            BullPaymentDestinationInput(
              key: ValueKey('send-recipient-address-${recipients[index].id}'),
              value: recipients[index].address,
              hint: context.loc.sendPasteAddressOrInvoice,
              onChanged: (value) =>
                  onAddressChanged(recipients[index].id, value),
              pasteLabel: MaterialLocalizations.of(context).pasteButtonLabel,
              scanLabel: context.silentLoc.silentScan,
              clearLabel: context.silentLoc.silentClearButton,
              onClear: () => onAddressChanged(recipients[index].id, ''),
              error: recipients[index].address.isNotEmpty
                  ? context.loc.sendErrorInvalidAddressOrInvoice
                  : null,
              onPaste: () async {
                final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
                if (clipboard == null || !context.mounted) return;
                await onAddressChanged(
                  recipients[index].id,
                  clipboard.text ?? '',
                );
              },
              onScan: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => FullScreenScannerView(
                    onScannedPaymentRequest: (raw) =>
                        onAddressChanged(recipients[index].id, raw),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

/// "RECIPIENT 2" as a section label (prototype `.sec`), with a red Remove
/// link on its right.
class _RecipientHeader extends StatelessWidget {
  const _RecipientHeader({
    required this.label,
    this.removeLabel,
    this.removeText,
    this.onRemove,
  });

  final String label;

  /// The control's name, "Remove Recipient"; [removeText] is what it shows.
  final String? removeLabel;
  final String? removeText;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final style = context.bullType.sectionLabel;
    final removeLabel = this.removeLabel;
    final onRemove = this.onRemove;
    return Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                label.toUpperCase(),
                style: style.copyWith(color: context.bull.textMuted),
              ),
            ),
          ),
          if (removeLabel != null && onRemove != null)
            BullFieldAction(
              label: removeLabel,
              onPressed: onRemove,
              decorateChild: false,
              child: Text(
                (removeText ?? removeLabel).toUpperCase(),
                style: style.copyWith(color: context.bull.primary),
              ),
            ),
        ],
      ),
    );
  }
}

/// A confirmed recipient, drawn as the Send page draws a recognised
/// address: the white field with the destination and its kind below.
class _RecipientRow extends StatelessWidget {
  const _RecipientRow({required this.recipient, this.wallet});

  final SendRecipientDraft recipient;
  final SendSource? wallet;

  @override
  Widget build(BuildContext context) => _RecipientCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: BullSpacing.md,
        vertical: BullSpacing.xs,
      ),
      child: _RecipientDestination(recipient: recipient, wallet: wallet),
    ),
  );
}

/// The white field shared by every recipient (prototype `.field`).
class _RecipientCard extends StatelessWidget {
  const _RecipientCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 56),
    alignment: AlignmentDirectional.centerStart,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: context.bull.cardBackground,
      borderRadius: BorderRadius.circular(context.bullShapes.input),
      border: Border.all(color: context.bull.border),
    ),
    child: child,
  );
}

/// The destination and its kind: "Bitcoin address", or the wallet's name
/// with "My wallet · address" below.
class _RecipientDestination extends StatelessWidget {
  const _RecipientDestination({required this.recipient, this.wallet});

  final SendRecipientDraft recipient;
  final SendSource? wallet;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final caption = context.bullType.label.copyWith(
      fontWeight: FontWeight.w400,
      color: colors.textMuted,
    );
    final ownWallet = wallet;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (ownWallet != null) ...[
          Text(
            ownWallet.displayLabel(context),
            style: context.bullType.body.copyWith(color: colors.text),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Row(
            children: [
              Text('${context.loc.sendMyWallet} · ', style: caption),
              Expanded(child: AddressViewer(recipient.address, style: caption)),
            ],
          ),
        ] else ...[
          AddressViewer(
            recipient.address,
            style: context.bullType.body.copyWith(color: colors.text),
          ),
          Text(context.loc.exchangeDcaAddressLabelBitcoin, style: caption),
        ],
      ],
    );
  }
}

class AddRecipientButton extends StatelessWidget {
  final bool canAdd;
  final Future<void> Function() onAdd;
  final VoidCallback? onMyWallet;

  const AddRecipientButton({
    super.key,
    required this.canAdd,
    required this.onAdd,
    this.onMyWallet,
  });

  @override
  Widget build(BuildContext context) {
    if (!canAdd) return const SizedBox.shrink();
    final style = context.bullType.body.copyWith(fontWeight: FontWeight.w500);
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.loc.sendAdd, style: context.bullType.body),
          const Gap(8),
          Row(
            children: [
              Expanded(
                child: BullButton.secondary(
                  label: context.loc.sendRecipient,
                  onPressed: onAdd,
                  iconData: Icons.person,
                  iconFirst: true,
                  height: 48,
                  textStyle: style,
                ),
              ),
              const Gap(8),
              Expanded(
                child: BullButton.secondary(
                  label: context.loc.sendMyWallet,
                  onPressed: onMyWallet,
                  iconData: Icons.account_balance_wallet,
                  iconFirst: true,
                  height: 48,
                  textStyle: style,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RecipientAmounts extends StatelessWidget {
  final List<SendRecipientDraft> recipients;
  final List<int> preparedAmounts;
  final bool isSweep;
  final String inputCurrency;
  final Map<int, FocusNode> focusNodes;
  final Map<int, SendSource> internalRecipientWallets;
  final Set<int> qrAmountRecipientIds;
  final int? feeSat;
  final int fixedTotalSat;
  final Widget? amountHeader;
  final Widget Function(SendRecipientDraft recipient, FocusNode? focusNode)?
  amountFieldBuilder;
  final String? error;
  final ValueChanged<int> onRemoveRecipient;
  final Future<void> Function(int id, String value) onAmountChanged;
  final void Function(int id, bool receivesRemainder) onRemainderChanged;
  final Widget Function(int amountSat, {bool emphasized}) amountBuilder;

  const RecipientAmounts({
    super.key,
    required this.recipients,
    required this.preparedAmounts,
    required this.isSweep,
    required this.inputCurrency,
    required this.focusNodes,
    required this.error,
    required this.onRemoveRecipient,
    required this.onAmountChanged,
    required this.onRemainderChanged,
    required this.amountBuilder,
    this.internalRecipientWallets = const {},
    this.qrAmountRecipientIds = const {},
    this.feeSat,
    this.fixedTotalSat = 0,
    this.amountHeader,
    this.amountFieldBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final remainderId = recipients
        .where((recipient) => recipient.receivesRemainder)
        .firstOrNull
        ?.id;
    final hasRemainder = remainderId != null;
    final totalRecipients = hasRemainder
        ? preparedAmounts.length == recipients.length
              ? preparedAmounts.fold<int>(0, (total, amount) => total + amount)
              : null
        : fixedTotalSat;
    final fee = feeSat;
    final totalDebited = totalRecipients != null && fee != null
        ? totalRecipients + fee
        : null;
    final muted = context.bullType.label.copyWith(
      color: context.appColors.textMuted,
      fontWeight: FontWeight.w400,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Prototype `s-multi`: section labels, the unit on the right.
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  context.loc.sendRecipients.toUpperCase(),
                  style: context.bullType.sectionLabel.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              ),
            ),
            ?amountHeader,
          ],
        ),
        for (var index = 0; index < recipients.length; index++)
          _RecipientAmountRow(
            label: context.loc.sendRecipientNumber(index + 1),
            recipient: recipients[index],
            wallet: internalRecipientWallets[recipients[index].id],
            note: recipients[index].receivesRemainder
                ? context.loc.sendRestCalculated
                : qrAmountRecipientIds.contains(recipients[index].id)
                ? context.loc.sendAmountFromQrEditable
                : null,
            amount: amountFieldBuilder != null
                ? Semantics(
                    label: context.loc.sendRecipientNumber(index + 1),
                    child: amountFieldBuilder?.call(
                      recipients[index],
                      focusNodes[recipients[index].id],
                    ),
                  )
                : BullInputText(
                    key: ValueKey(
                      'send-recipient-amount-${recipients[index].id}',
                    ),
                    onChanged: (value) =>
                        onAmountChanged(recipients[index].id, value),
                    // The rest is computed after fees, so it is shown, not typed.
                    value: !recipients[index].receivesRemainder
                        ? recipients[index].amount
                        : preparedAmounts.length > index
                        ? NumberFormat('#,##0').format(preparedAmounts[index])
                        : '…',
                    hint: context.loc.coreScreensAmountLabel,
                    suffixText: recipients[index].receivesRemainder
                        ? context.loc.sendSats
                        : inputCurrency,
                    style: context.bullType.body,
                    onlyNumbers: true,
                    focusNode: focusNodes[recipients[index].id],
                    disabled: recipients[index].receivesRemainder,
                  ),
          ),
        const Gap(BullSpacing.md),
        _RecipientHeader(label: context.loc.sendRestGoesTo),
        Row(
          children: [
            Expanded(
              child: BullDropdown<int>(
                value: remainderId ?? -1,
                items: [
                  if (!isSweep)
                    BullPickerItem(value: -1, label: context.loc.sendRestNone),
                  for (var index = 0; index < recipients.length; index++)
                    BullPickerItem(
                      value: recipients[index].id,
                      label: context.loc.sendRecipientNumber(index + 1),
                    ),
                ],
                onChanged: (value) {
                  if (value == -1) {
                    if (remainderId != null) {
                      onRemainderChanged(remainderId, false);
                    }
                  } else {
                    onRemainderChanged(value, true);
                  }
                },
              ),
            ),
          ],
        ),
        // Only when nobody takes the rest does it stay behind as change.
        if (!isSweep && !hasRemainder) ...[
          const Gap(4),
          Text(context.loc.sendRestChangeHint, style: muted),
        ],
        const Gap(BullSpacing.md),
        _AmountSummaryRow(
          label: context.loc.sendToRecipients,
          value: totalRecipients,
          amountBuilder: amountBuilder,
        ),
        _AmountSummaryRow(
          label: context.loc.sendEstimatedNetworkFee,
          value: fee,
          amountBuilder: amountBuilder,
        ),
        const Gap(BullSpacing.xs),
        Divider(height: 1, color: context.appColors.border),
        const Gap(BullSpacing.xs),
        _AmountSummaryRow(
          label: context.loc.sendTotal,
          value: totalDebited,
          amountBuilder: amountBuilder,
          emphasized: true,
        ),
        if (error case final message?) ...[
          const Gap(8),
          Text(
            message,
            style: muted.copyWith(color: context.appColors.error),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

/// One recipient (prototype `s-multi`): its section label, then one field
/// with the destination on the left and the amount on the right.
class _RecipientAmountRow extends StatelessWidget {
  final String label;
  final SendRecipientDraft recipient;
  final SendSource? wallet;
  final String? note;
  final Widget amount;

  const _RecipientAmountRow({
    required this.label,
    required this.recipient,
    required this.wallet,
    required this.note,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RecipientHeader(label: label),
        // One field per recipient: where it goes, then how much.
        _RecipientCard(
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(
                    BullSpacing.md,
                    BullSpacing.xs,
                    BullSpacing.sm,
                    BullSpacing.xs,
                  ),
                  child: _RecipientDestination(
                    recipient: recipient,
                    wallet: wallet,
                  ),
                ),
              ),
              // The amount input measures its own width, so the divider
              // takes a fixed height rather than the row's intrinsic one.
              SizedBox(
                height: 32,
                child: VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: context.bull.outlineVariant,
                ),
              ),
              SizedBox(width: 128, child: amount),
            ],
          ),
        ),
        if (note case final text?) ...[
          const Gap(BullSpacing.xxs),
          Text(
            text,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ],
      ],
    ),
  );
}

class _AmountSummaryRow extends StatelessWidget {
  const _AmountSummaryRow({
    required this.label,
    required this.value,
    required this.amountBuilder,
    this.emphasized = false,
  });
  final String label;
  final int? value;
  final Widget Function(int amountSat, {bool emphasized}) amountBuilder;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: BullSpacing.xxs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: emphasized
                ? context.bullType.body.copyWith(fontWeight: FontWeight.w600)
                : context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                    color: context.appColors.textMuted,
                  ),
          ),
        ),
        if (value case final amount?)
          amountBuilder(amount, emphasized: emphasized)
        else
          Text('…', style: context.bullType.label),
      ],
    ),
  );
}
