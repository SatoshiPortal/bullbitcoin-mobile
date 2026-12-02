import 'package:address_view/address_view.dart';
import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:fees/fees.dart';
import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:spend/spend.dart';
import 'package:swap_feature/src/domain/usecases/load_swap_wallets_usecase.dart';
import 'package:swap_feature/src/autoswap/domain/autoswap_provider_port.dart';
import 'package:labels/labels.dart';
import 'package:bull_logger/bull_logger.dart';

class BoltzAutoswapProvider implements AutoswapProviderPort {
  final GetSwapLimitsAndFeesUsecase _getSwapLimitsAndFees;
  final CreateLiquidToBitcoinSwapUsecase _createLiquidToBitcoinSwap;
  final RecordSwapLockupUsecase _recordSwapLockup;
  final RecordPendingSwapLockupUsecase _recordPendingLockup;
  final DropPendingSwapLockupUsecase _dropPendingLockup;
  final LoadSwapWalletsUsecase _walletRepository;
  final Spend _spend;
  final AddressView _getReceiveAddress;
  final Labels _labelsFacade;

  const BoltzAutoswapProvider(
    this._getSwapLimitsAndFees,
    this._createLiquidToBitcoinSwap,
    this._recordSwapLockup,
    this._recordPendingLockup,
    this._dropPendingLockup,
    this._walletRepository,
    this._spend,
    this._getReceiveAddress,
    this._labelsFacade,
  );

  @override
  Future<Result<String, AutoswapFailure>> execute(
    AutoSwap settings, {
    required LiquidNetwork network,
  }) async {
    try {
      final List<SwapWallet> wallets;
      switch (await _walletRepository.execute(network.env)) {
        case Ok(:final value):
          wallets = value;
        case Err(:final failure):
          return Err(
            AutoswapProviderFailure('wallets: ${failure.runtimeType}'),
          );
      }
      final liquidWallet = wallets
          .where((wallet) => wallet.isDefault && wallet.network == network)
          .firstOrNull;
      final recipientWallet = wallets
          .where(
            (wallet) =>
                wallet.id == settings.recipientWalletId &&
                wallet.isBitcoin &&
                wallet.network.env == network.env,
          )
          .firstOrNull;
      if (liquidWallet == null ||
          recipientWallet == null ||
          !recipientWallet.isBitcoin) {
        return const Err(AutoswapNoWalletFailure());
      }
      if (liquidWallet.isHardwareWallet) {
        return const Err(AutoswapUnsupportedWalletFailure());
      }

      final balanceSat = liquidWallet.balanceSat?.toInt();
      if (balanceSat == null) {
        return const Err(AutoswapExecutionFailure('SwapWallet unavailable'));
      }
      if (!settings.passedRequiredBalance(balanceSat)) {
        return Err(
          AutoswapInsufficientBalanceFailure(
            currentBalanceSats: balanceSat,
            requiredThresholdSats: settings.triggerBalanceSats,
          ),
        );
      }
      final WalletAddress fallback;
      switch (await _getReceiveAddress.receiveAddress(
        walletId: liquidWallet.id,
      )) {
        case Ok(:final value):
          fallback = value;
        case Err():
          return const Err(
            AutoswapExecutionFailure('Receive address unavailable'),
          );
      }
      final feeResult = await _estimateNetworkFee(
        walletId: liquidWallet.id,
        address: fallback.address,
        amountSat: balanceSat - settings.balanceThresholdSats,
      );
      final int networkFeeSat;
      switch (feeResult) {
        case Ok(:final value):
          networkFeeSat = value;
        case Err(:final failure):
          return Err(failure);
      }
      final amountSat =
          balanceSat - settings.balanceThresholdSats - networkFeeSat;
      if (amountSat <= 0) {
        return const Err(AutoswapInsufficientBalanceFailure());
      }

      final SwapLimits limits;
      final SwapFees providerFees;
      switch (await _getSwapLimitsAndFees.execute(SwapType.liquidToBitcoin)) {
        case Ok(:final value):
          (limits, providerFees) = value;
        case Err(:final failure):
          return Err(AutoswapProviderFailure(failure.runtimeType.toString()));
      }
      if (!limits.accepts(amountSat)) {
        return const Err(AutoswapAmountOutOfBoundsFailure());
      }
      final quotedProviderPercent = providerFees.boltzPercent ?? 0;
      if (quotedProviderPercent > SwapFeePercent.highProviderFeePercent) {
        return Err(
          AutoswapProviderFeeTooHighFailure(feePercent: quotedProviderPercent),
        );
      }
      final totalFeePercent =
          providerFees.totalFeeAsPercentOfAmount(amountSat) +
          (networkFeeSat / amountSat * 100);
      if (!settings.withinFeeThreshold(totalFeePercent)) {
        return Err(
          AutoswapFeeLimitExceededFailure(
            feePercent: totalFeePercent,
            thresholdPercent: settings.feeThresholdPercent,
          ),
        );
      }

      final ChainSwap swap;
      switch (await _createLiquidToBitcoinSwap.execute(
        sendWalletId: liquidWallet.id,
        amountSat: amountSat,
        destination: ToWallet(recipientWallet.id),
      )) {
        case Ok(:final value):
          swap = value;
        case Err(:final failure):
          return Err(_creationFailure(failure));
      }
      final preparation = await _spend.prepareLiquid(
        walletId: liquidWallet.id,
        address: swap.paymentAddress,
        amountSat: swap.paymentAmount,
        feeRate: NetworkFeeRelayPolicy.minRelay,
      );
      final PreparedLiquidSpend prepared;
      switch (preparation) {
        case Ok(:final value):
          prepared = value;
        case Err(:final failure):
          return Err(AutoswapExecutionFailure(failure.runtimeType.toString()));
      }
      final actualAmount = prepared.amountSent.value.toInt();
      final actualFeeSat = prepared.fee.value.toInt();
      if (actualAmount != swap.paymentAmount) {
        return const Err(AutoswapPayinMismatchFailure());
      }
      if (balanceSat - actualAmount - actualFeeSat <
          settings.balanceThresholdSats) {
        return const Err(AutoswapTargetBalanceFailure());
      }
      final deliveredSat = swap.expectedOnchainAmount;
      if (deliveredSat == null) {
        return const Err(AutoswapProviderFailure('no committed amount'));
      }
      if (swap.isProviderFeeHigh) {
        return Err(
          AutoswapProviderFeeTooHighFailure(
            feePercent: swap.providerFeePercent,
          ),
        );
      }
      final keptSat = actualAmount > deliveredSat
          ? actualAmount - deliveredSat
          : 0;
      final actualTotalFeePercent =
          (keptSat + (swap.fees?.claimFee ?? 0) + actualFeeSat) /
          actualAmount *
          100;
      if (!settings.withinFeeThreshold(actualTotalFeePercent)) {
        return Err(
          AutoswapFeeLimitExceededFailure(
            feePercent: actualTotalFeePercent,
            thresholdPercent: settings.feeThresholdPercent,
          ),
        );
      }
      final SignedLiquidSpend signed;
      switch (await _spend.signLiquid(prepared: prepared)) {
        case Ok(:final value):
          signed = value;
        case Err(:final failure):
          return Err(AutoswapExecutionFailure(failure.runtimeType.toString()));
      }
      // Stored before the broadcast so an unclear outcome is settled from
      // this exact transaction and the swap can never be funded twice.
      if (await _recordPendingLockup.execute(
            swapId: swap.id,
            signedTx: signed.signedPset,
          )
          case Err(:final failure)) {
        return Err(AutoswapExecutionFailure(failure.runtimeType.toString()));
      }
      final String txid;
      switch (await _spend.broadcastLiquid(signed)) {
        case Ok(:final value):
          txid = value.txid;
        case Err(:final failure):
          if (failure is SpendBroadcastRejectedFailure ||
              failure is SpendDeveloperAuthorizationFailure) {
            final _ = await _dropPendingLockup.execute(swap.id);
          }
          return Err(AutoswapExecutionFailure(failure.runtimeType.toString()));
      }
      final recorded = await _recordSwapLockup.execute(
        swapId: swap.id,
        txid: txid,
        lockupFeeSat: actualFeeSat,
      );
      if (recorded case Err(:final failure)) {
        log.warning(
          '[Autoswap] lockup broadcast but not recorded '
          '(${failure.runtimeType}); the swap status will backfill it',
        );
      }
      await _labelsFacade.store(
        NewLabel.tx(
          transactionId: txid,
          origin: liquidWallet.id,
          label: LabelSystem.autoSwap.label,
        ),
      );
      return Ok(swap.id);
    } catch (error) {
      return Err(AutoswapExecutionFailure(error.runtimeType.toString()));
    }
  }

  AutoswapFailure _creationFailure(SwapsFailure failure) => switch (failure) {
    SwapsBoltzUnavailableFailure() => AutoswapBoltzUnavailableFailure(
      failure.logMessage,
    ),
    SwapsAmountOutOfLimitsFailure() => const AutoswapAmountOutOfBoundsFailure(),
    _ => AutoswapProviderFailure(failure.runtimeType.toString()),
  };

  Future<Result<int, AutoswapFailure>> _estimateNetworkFee({
    required String walletId,
    required String address,
    required int amountSat,
  }) async {
    final preparation = await _spend.prepareLiquid(
      walletId: walletId,
      address: address,
      amountSat: amountSat,
      feeRate: NetworkFeeRelayPolicy.minRelay,
    );
    return preparation
        .map((value) => value.fee.value.toInt())
        .mapErr(
          (failure) => AutoswapExecutionFailure(failure.runtimeType.toString()),
        );
  }
}
