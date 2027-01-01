import 'package:bull_ark/bull_ark.dart';
import 'package:swap_pages/swap_pages.dart' show ArkSwapPage;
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
  });

  @override
  State<InternalTransferForm> createState() => _InternalTransferFormState();
}

class _InternalTransferFormState extends State<InternalTransferForm> {
  String? _from, _to;
  late final TextEditingController _amountController;
  late String _lastAmountText;

  @override
  void initState() {
    super.initState();
    _lastAmountText = widget.initialAmount;
    _amountController = TextEditingController(text: widget.initialAmount);
    _amountController.addListener(_onAmountTextChanged);
  }

  @override
  void dispose() {
    _amountController
      ..removeListener(_onAmountTextChanged)
      ..dispose();
    super.dispose();
  }

  void _onAmountTextChanged() {
    final text = _amountController.text;
    if (text == _lastAmountText) return;
    _lastAmountText = text;
    widget.onEdit?.call();
    setState(() {});
  }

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

  String _networkFor(BuildContext context, TransferWalletKind kind) {
    final copy = context.swapCopyForLocale;
    return switch (kind) {
      TransferWalletKind.bitcoin => copy.transactionNetworkBitcoin,
      TransferWalletKind.liquid => copy.transactionNetworkLiquid,
      TransferWalletKind.ark => copy.transactionNetworkArk,
    };
  }

  String _walletCaption(
    BuildContext context,
    TransferWallet wallet,
    String unitLabel,
  ) =>
      '${_networkFor(context, wallet.kind)} · ${_walletBalance(context, wallet, unitLabel)}';

  String? _walletBalance(
    BuildContext context,
    TransferWallet wallet,
    String unitLabel,
  ) {
    final balance = wallet.balance;
    if (balance == null) return null;
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    if (preferences == null ||
        !preferences.isReady ||
        preferences.hideAmounts) {
      return BullUiLocalizations.of(context).amountHidden;
    }
    return '${_format(balance)} $unitLabel';
  }

  void _pick(String id, {required bool from}) {
    widget.onEdit?.call();
    setState(() {
      final previous = from ? _from : _to;
      if (from) {
        _from = id;
        if (_to == id) _to = previous;
      } else {
        _to = id;
        if (_from == id) _from = previous;
      }
    });
  }

  Future<void> _openPicker(
    BuildContext context, {
    required String title,
    required TransferWallet selected,
    required bool from,
    required String unitLabel,
  }) async {
    final wallets = _wallets;
    final index = await showBullPickerItemsSheet<String>(
      context: context,
      title: title,
      value: selected.id,
      items: [
        for (final wallet in wallets)
          BullPickerItem<String>(
            value: wallet.id,
            label: wallet.label,
            subtitle: _walletCaption(context, wallet, unitLabel),
          ),
      ],
    );
    if (index == null || !mounted || widget.busy) return;
    _pick(wallets[index].id, from: from);
  }

  @override
  Widget build(BuildContext context) {
    final wallets = _wallets;
    final defaultFrom = wallets
        .where((w) => w.id == widget.ark.boardSourceWalletId)
        .firstOrNull;
    final from =
        wallets.where((w) => w.id == _from).firstOrNull ??
        defaultFrom ??
        wallets
            .where((w) => w.canSend && w.kind != TransferWalletKind.ark)
            .firstOrNull;
    final to = wallets.where((w) => w.id == _to).firstOrNull ?? wallets.last;
    _from = from?.id;
    _to = to.id;
    final rawAmount = _amountController.text;
    final transfer = from == null
        ? null
        : InternalTransfer(
            from: from,
            to: to,
            ark: widget.ark,
            rawAmount: rawAmount,
          );
    final failure = widget.failure ?? transfer?.failure;
    final showFailure =
        failure != null &&
        (rawAmount.isNotEmpty || failure is SwapUnsupportedNetworkFailure);
    final copy = context.swapCopyForLocale;
    final unit = copy.settingsPayjoinSatsUnit;
    final available = from == null ? null : _walletBalance(context, from, unit);

    return ArkSwapPage(
      title: copy.swapTransferTitle,
      onBack: () => Navigator.pop(context),
      onExternal: widget.busy ? null : widget.onExternal,
      wallets: BullTransferPairCard(
        from: BullTransferParty(
          rowKey: const ValueKey('transfer-from'),
          directionLabel: copy.swapFromLabel,
          name: from?.label,
          balance: from == null ? null : _walletCaption(context, from, unit),
          onTap: widget.busy || from == null
              ? null
              : () => _openPicker(
                  context,
                  title: copy.swapFromLabel,
                  selected: from,
                  from: true,
                  unitLabel: unit,
                ),
        ),
        to: BullTransferParty(
          rowKey: const ValueKey('transfer-to'),
          directionLabel: copy.swapToLabel,
          name: to.label,
          balance: _walletCaption(context, to, unit),
          onTap: widget.busy
              ? null
              : () => _openPicker(
                  context,
                  title: copy.swapToLabel,
                  selected: to,
                  from: false,
                  unitLabel: unit,
                ),
        ),
        switchTooltip: widget.busy || from == null || !to.canSend
            ? null
            : copy.swapTransferDirection,
        onSwitch: widget.busy || from == null || !to.canSend
            ? null
            : () {
                widget.onEdit?.call();
                setState(() {
                  final old = _from;
                  _from = _to;
                  _to = old;
                });
              },
      ),
      amount: BullHeroAmountField(
        key: const ValueKey('transfer-amount'),
        controller: _amountController,
        code: unit.toUpperCase(),
        decimals: 0,
        readOnly: widget.busy,
        error: showFailure && failure is SwapAmountOutOfBoundsFailure,
        semanticsLabel: copy.swapAmountLabel,
      ),
      balance:
          '${copy.swapAvailableBalance} ${available ?? (widget.busy ? '…' : copy.walletLoadFailed)}',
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
