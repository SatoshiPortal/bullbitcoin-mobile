import 'package:bull_ark/bull_ark.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:intl/intl.dart';
import 'package:swaps/order_swaps.dart';

import '../domain/entities/internal_transfer.dart';
import '../presentation/swap_failure_l10n.dart';
import '../swap_l10n.dart';

/// Local picker/focus/input state belongs to this widget. Native operations remain with the Ark feature after an explicit Review action.
class InternalTransferForm extends StatefulWidget {
  final List<TransferWallet> wallets;
  final ArkTransferContext ark;
  final bool busy;
  final SwapFailure? failure;
  final void Function(InternalTransfer) onContinue;
  final VoidCallback onExternal;
  final VoidCallback? onEdit;
  final String initialAmount;
  final bool restrictSourcesToSendable;

  const InternalTransferForm({
    super.key,
    required this.wallets,
    required this.ark,
    required this.onContinue,
    required this.onExternal,
    this.busy = false,
    this.failure,
    this.onEdit,
    this.initialAmount = '',
    this.restrictSourcesToSendable = false,
  });

  @override
  State<InternalTransferForm> createState() => _InternalTransferFormState();
}

class _InternalTransferFormState extends State<InternalTransferForm> {
  String? _from, _to;
  late String _amount = widget.initialAmount;

  List<TransferWallet> get _wallets => [
    ...widget.wallets,
    TransferWallet(
      id: 'ark:${widget.ark.config.id.canonical}',
      label: 'Ark',
      kind: TransferWalletKind.ark,
      network: widget.ark.config.id.network,
      balance: widget.ark.snapshot.stale
          ? null
          : widget.ark.snapshot.spendable?.value,
      canSend: !widget.ark.snapshot.stale,
    ),
  ];

  String _format(BigInt value) =>
      NumberFormat.decimalPattern().format(value.toInt());

  void _pick(String id, {required bool from}) {
    widget.onEdit?.call();
    setState(() {
      final previous = from ? _from : _to;
      if (from) {
        _from = id;
        if (_to == id) _to = previous;
      } else {
        _to = id;
        if (_from == id) {
          _from = _wallets.any((w) => w.id == previous && !w.isDestination)
              ? previous
              : null;
        }
      }
    });
  }

  Widget _picker(
    TransferWallet selected,
    List<TransferWallet> choices,
    bool from,
  ) => BullDropdown<String>(
    key: ValueKey(from ? 'transfer-from' : 'transfer-to'),
    value: selected.id,
    onChanged: widget.busy ? null : (id) => _pick(id, from: from),
    items: [
      for (final wallet in choices)
        BullPickerItem(
          value: wallet.id,
          label: wallet.label,
          leading: BullIcon(
            wallet.kind == TransferWalletKind.ark
                ? BullIcons.accountBalanceWallet
                : wallet.kind == TransferWalletKind.bitcoin
                ? BullIcons.currencyBitcoin
                : BullIcons.payments,
            color: wallet.kind == TransferWalletKind.bitcoin
                ? context.bull.bitcoinOrange
                : wallet.kind == TransferWalletKind.liquid
                ? context.bull.info
                : context.bull.text,
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final wallets = _wallets;
    final sources = wallets
        .where(
          (w) =>
              !w.isDestination &&
              (!widget.restrictSourcesToSendable || w.canSend),
        )
        .toList();
    final defaultFrom = sources
        .where((w) => w.id == widget.ark.boardSourceWalletId)
        .firstOrNull;
    final from =
        sources.where((w) => w.id == _from).firstOrNull ??
        defaultFrom ??
        sources
            .where((w) => w.canSend && w.kind != TransferWalletKind.ark)
            .firstOrNull;
    final targets = wallets
        .where(
          (w) =>
              !w.isSource &&
              w.id != from?.id &&
              w.canReceive &&
              (!w.isDestination ||
                  (from?.kind == TransferWalletKind.bitcoin &&
                      from?.isSource != true &&
                      from?.network == w.network)),
        )
        .toList();
    final to =
        targets.where((w) => w.id == _to).firstOrNull ?? targets.lastOrNull;
    _from = from?.id;
    _to = to?.id;
    final transfer = (from == null || to == null)
        ? null
        : InternalTransfer(
            from: from,
            to: to,
            ark: widget.ark,
            rawAmount: _amount,
          );
    final failure = widget.failure ?? transfer?.failure;
    final showFailure =
        failure != null &&
        (_amount.isNotEmpty || failure is SwapUnsupportedNetworkFailure);
    final copy = context.swapCopyForLocale;
    return ArkSwapPage(
      title: copy.swapTransferTitle,
      onBack: () => Navigator.pop(context),
      description: copy.swapInternalTransferDescription,
      transferModeLabel: copy.swapInternalTransferTitle,
      onExternal: widget.busy ? null : (_) => widget.onExternal(),
      fromLabel: copy.swapFromLabel,
      from: from == null ? null : _picker(from, sources, true),
      direction: Semantics(
        label: copy.swapTransferDirection,
        button: true,
        enabled:
            !widget.busy &&
            from != null &&
            to != null &&
            to.canSend &&
            !to.isDestination &&
            from.canReceive,
        child: GestureDetector(
          onTap:
              widget.busy ||
                  from == null ||
                  to == null ||
                  !to.canSend ||
                  to.isDestination ||
                  !from.canReceive
              ? null
              : () {
                  widget.onEdit?.call();
                  setState(() {
                    final old = _from;
                    _from = _to;
                    _to = old;
                  });
                },
          child: Padding(
            padding: const EdgeInsets.all(BullSpacing.sm),
            child: BullIcon(BullIcons.swapHoriz, color: context.bull.primary),
          ),
        ),
      ),
      toLabel: copy.swapToLabel,
      to: to == null ? const SizedBox.shrink() : _picker(to, targets, false),
      amountLabel: copy.swapAmountLabel,
      amount: BullInputText(
        uiKey: const ValueKey('transfer-amount'),
        value: _amount,
        hint: copy.swapAmountPlaceholder,
        suffixText: copy.settingsPayjoinSatsUnit,
        style: context.bullType.headline.copyWith(color: context.bull.primary),
        disabled: widget.busy,
        digitsOnly: true,
        onlyNumbers: true,
        onChanged: (value) {
          widget.onEdit?.call();
          setState(() => _amount = value);
        },
      ),
      balance:
          '${copy.swapAvailableBalance} ${switch (from?.balance) {
            final balance? => '${_format(balance)} ${copy.settingsPayjoinSatsUnit}',
            null => widget.busy ? '…' : copy.walletLoadFailed,
          }}',
      maxLabel: copy.swapMaxButton,
      error: showFailure
          ? switch (failure) {
              SwapUnsupportedNetworkFailure() => copy.swapArkRouteUnavailable,
              SwapAmountOutOfBoundsFailure(
                isMinimum: true,
                limitAmountSat: final limit?,
              ) =>
                copy.swapArkBelowMinimum(_format(limit)),
              SwapAmountOutOfBoundsFailure(isMinimum: false) =>
                copy.swapInsufficientFunds,
              final failure => failure.toTranslated(context),
            }
          : null,
      // The minimum shows only once an amount is typed below it, in red above.
      feeReview: (transfer?.usesArk ?? false) ? copy.swapArkFeeReview : null,
      continueLabel: copy.swapContinueButton,
      onContinue: (widget.busy || transfer == null || failure != null)
          ? null
          : () => widget.onContinue(transfer),
    );
  }
}
