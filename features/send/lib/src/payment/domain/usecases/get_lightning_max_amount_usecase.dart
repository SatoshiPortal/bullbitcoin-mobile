import 'package:fees/fees.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:spend/spend.dart';
import 'package:swaps/swaps.dart';

import '../boltz_swap_failure_to_send_failure.dart';
import '../lightning_max_amount.dart';
import '../send_failure.dart';
import '../send_source.dart';

/// The largest Lightning amount [SendSource] can pay through a Boltz
/// submarine swap: what is left of the spendable coins once the network fee of
/// the lockup and the swap fees are set aside.
///
/// The lockup pays the exact amount the swap asks for, so the answer is
/// checked by building that payment to a placeholder of the lockup's script
/// type. Nothing built here is signed or broadcast.
class GetLightningMaxAmountUsecase {
  final Spend _spend;
  final GetSwapLimitsAndFeesUsecase _getLimitsAndFees;

  const GetLightningMaxAmountUsecase(this._spend, this._getLimitsAndFees);

  /// [recipientMinimumSat] and [recipientMaximumSat] are the bounds the
  /// Lightning recipient accepts. [selectedInputs], [selectedOnly] and
  /// [replaceByFee] must be the ones the lockup is later built with.
  @useResult
  Future<Result<int, SendFailure>> execute({
    required SendSource wallet,
    required NetworkFee networkFee,
    int recipientMinimumSat = 1,
    int? recipientMaximumSat,
    Set<Outpoint>? selectedInputs,
    bool selectedOnly = false,
    bool replaceByFee = true,
  }) async {
    final String address;
    try {
      address = boltzLockupEstimateAddress(wallet.network);
    } on UnsupportedNetworkException {
      return const Err(SendSwapRouteUnavailableFailure());
    }
    final SwapLimits limits;
    final SwapFees fees;
    switch (await _getLimitsAndFees.execute(
      wallet.isLiquid
          ? SwapType.liquidToLightning
          : SwapType.bitcoinToLightning,
    )) {
      case Ok(value: (final swapLimits, final swapFees)):
        limits = swapLimits;
        fees = swapFees;
      case Err(:final failure):
        return Err(failure.toSendFailure(amountSat: 0));
    }
    final feePercent = fees.boltzPercent;
    final minerFeesSat = fees.claimFee;
    if (feePercent == null || minerFeesSat == null) {
      return const Err(SendFeesUnavailableFailure('submarine fees missing'));
    }

    final lockup = _Lockup(
      spend: _spend,
      walletId: wallet.id,
      address: address,
      networkFee: networkFee,
      selectedInputs: selectedInputs,
      selectedOnly: selectedOnly,
      replaceByFee: replaceByFee,
    );
    final List<int> budgetsSat;
    switch (await (wallet.isLiquid
        ? lockup.liquidBudgetsSat()
        : lockup.bitcoinBudgetsSat())) {
      case Ok(:final value):
        budgetsSat = value;
      case Err(:final failure):
        return Err(failure);
    }

    final minimumSat = recipientMinimumSat > limits.min
        ? recipientMinimumSat
        : limits.min;
    final maximumSat =
        recipientMaximumSat != null && recipientMaximumSat < limits.max
        ? recipientMaximumSat
        : limits.max;
    for (final budgetSat in budgetsSat) {
      final affordableSat = maxSubmarineInvoiceSat(
        budgetSat: budgetSat,
        feePercent: feePercent,
        minerFeesSat: minerFeesSat,
      );
      final invoiceSat = affordableSat > maximumSat
          ? maximumSat
          : affordableSat;
      if (invoiceSat < minimumSat || invoiceSat <= 0) {
        return Err(
          SendAmountOutOfBoundsFailure(minimumSat: BigInt.from(minimumSat)),
        );
      }
      final lockupSat = submarineLockupCeilingSat(
        invoiceSat: invoiceSat,
        feePercent: feePercent,
        minerFeesSat: minerFeesSat,
      );
      if (await lockup.pays(lockupSat, liquid: wallet.isLiquid)) {
        return Ok(invoiceSat);
      }
    }
    return const Err(
      SendInsufficientBalanceFailure('no lockup fits the spendable coins'),
    );
  }
}

/// Trial builds of the lockup payment, to a placeholder address.
final class _Lockup {
  final Spend spend;
  final String walletId;
  final String address;
  final NetworkFee networkFee;
  final Set<Outpoint>? selectedInputs;
  final bool selectedOnly;
  final bool replaceByFee;

  const _Lockup({
    required this.spend,
    required this.walletId,
    required this.address,
    required this.networkFee,
    required this.selectedInputs,
    required this.selectedOnly,
    required this.replaceByFee,
  });

  /// What a Bitcoin wallet can lock: everything a drain leaves after its fee.
  /// A fixed payment of that amount needs no change output.
  Future<Result<List<int>, SendFailure>> bitcoinBudgetsSat() async {
    final drained = await spend.prepareBitcoin(
      walletId: walletId,
      recipients: [BitcoinTransactionRecipient.remainder(address: address)],
      networkFee: networkFee,
      selectedInputs: selectedInputs,
      selectedOnly: selectedOnly,
      replaceByFee: replaceByFee,
    );
    switch (drained) {
      case Ok(:final value):
        final recipientsSat = value.recipientAmountsSat;
        if (recipientsSat.length != 1) {
          return const Err(SendTransactionBuildFailure('drain has no output'));
        }
        return Ok([recipientsSat.single.value.toInt()]);
      case Err(:final failure):
        return Err(_failure(failure));
    }
  }

  /// What a Liquid wallet can lock, best first. A fixed Liquid payment always
  /// carries a change output of at least one satoshi, so its fee is higher
  /// than the drain's: the first budget measures that fee on a payment that
  /// leaves room for it, the second is that payment itself, already built.
  Future<Result<List<int>, SendFailure>> liquidBudgetsSat() async {
    final feeRate = networkFee;
    if (feeRate is! RelativeFee) {
      return const Err(SendFeesUnavailableFailure('liquid fee rate required'));
    }
    final liquidInputs = selectedOnly ? selectedInputs : null;
    final drained = await spend.prepareLiquid(
      walletId: walletId,
      address: address,
      feeRate: feeRate,
      drain: true,
      selectedInputs: liquidInputs,
    );
    final int spendableSat;
    final int drainFeeSat;
    switch (drained) {
      case Ok(:final value):
        drainFeeSat = value.fee.value.toInt();
        spendableSat = value.amountSent.value.toInt() + drainFeeSat;
      case Err(:final failure):
        return Err(_failure(failure));
    }
    // One more output cannot cost more than the whole drain did.
    final roomySat = spendableSat - 2 * drainFeeSat - 1;
    if (roomySat <= 0) return const Err(SendInsufficientBalanceFailure());
    final roomy = await spend.prepareLiquid(
      walletId: walletId,
      address: address,
      feeRate: feeRate,
      amountSat: roomySat,
      selectedInputs: liquidInputs,
    );
    return Ok([
      if (roomy case Ok(:final value))
        if (spendableSat - value.fee.value.toInt() - 1 > roomySat)
          spendableSat - value.fee.value.toInt() - 1,
      roomySat,
    ]);
  }

  Future<bool> pays(int amountSat, {required bool liquid}) async {
    if (liquid) {
      final feeRate = networkFee;
      if (feeRate is! RelativeFee) return false;
      final built = await spend.prepareLiquid(
        walletId: walletId,
        address: address,
        feeRate: feeRate,
        amountSat: amountSat,
        selectedInputs: selectedOnly ? selectedInputs : null,
      );
      return built is Ok;
    }
    final built = await spend.prepareBitcoin(
      walletId: walletId,
      recipients: [
        BitcoinTransactionRecipient.fixed(
          address: address,
          amountSat: Sats.fromInt(amountSat),
        ),
      ],
      networkFee: networkFee,
      selectedInputs: selectedInputs,
      selectedOnly: selectedOnly,
      replaceByFee: replaceByFee,
    );
    return built is Ok;
  }

  SendFailure _failure(SpendFailure failure) => switch (failure) {
    SpendInsufficientFundsFailure() ||
    SpendInsufficientFundsForFeesFailure() ||
    SpendNoSpendableInputsFailure() => const SendInsufficientBalanceFailure(),
    SpendConsolidationRequiredFailure() =>
      const SendConsolidationRequiredFailure(),
    _ => SendTransactionBuildFailure(failure.runtimeType.toString()),
  };
}
