import 'package:swaps/swaps.dart';

import '../domain/usecases/get_swap_rescue_wallets_usecase.dart';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart' show Ok, Err;
import 'package:secrets/secrets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum SwapRescueStatus { loading, ready, rescuing, success, error }

enum SwapRescueLockupStatus { notNeeded, loading, loaded, unavailable }

class SwapRescueState {
  final SwapRescueStatus status;
  final List<WalletRegistration> wallets;
  final String? selectedWalletId;
  final SwapsFailure? error;
  final SwapRescueLockupStatus lockupStatus;
  final RescueLockupAmounts lockup;
  final RescueAmountCheck lockupCheck;

  const SwapRescueState({
    this.status = SwapRescueStatus.loading,
    this.wallets = const [],
    this.selectedWalletId,
    this.error,
    this.lockupStatus = SwapRescueLockupStatus.notNeeded,
    this.lockup = const RescueLockupAmounts(),
    this.lockupCheck = RescueAmountCheck.ok,
  });

  bool get canRescue =>
      selectedWalletId != null &&
      status != SwapRescueStatus.rescuing &&
      status != SwapRescueStatus.success &&
      lockupStatus != SwapRescueLockupStatus.loading;

  SwapRescueState copyWith({
    SwapRescueStatus? status,
    List<WalletRegistration>? wallets,
    String? selectedWalletId,
    SwapsFailure? error,
    SwapRescueLockupStatus? lockupStatus,
    RescueLockupAmounts? lockup,
    RescueAmountCheck? lockupCheck,
  }) {
    return SwapRescueState(
      status: status ?? this.status,
      wallets: wallets ?? this.wallets,
      selectedWalletId: selectedWalletId ?? this.selectedWalletId,
      error: error,
      lockupStatus: lockupStatus ?? this.lockupStatus,
      lockup: lockup ?? this.lockup,
      lockupCheck: lockupCheck ?? this.lockupCheck,
    );
  }
}

class SwapRescueCubit extends Cubit<SwapRescueState> {
  final RescueSwapUsecase _rescueSwapUsecase;
  final GetSwapRescueWalletsUsecase _getRescueWalletsUsecase;
  final GetRescueLockupAmountsUsecase _getLockupAmountsUsecase;
  final RestoredSwap _restored;

  SwapRescueCubit({
    required this._rescueSwapUsecase,
    required this._getRescueWalletsUsecase,
    required this._getLockupAmountsUsecase,
    required this._restored,
  }) : super(const SwapRescueState()) {
    _loadWallets();
    loadLockup();
  }

  Future<void> loadLockup() async {
    if (!_restored.claimsProviderLockup) return;
    emit(state.copyWith(lockupStatus: SwapRescueLockupStatus.loading));
    final result = await _getLockupAmountsUsecase.execute(_restored);
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            lockupStatus: SwapRescueLockupStatus.loaded,
            lockup: value,
            lockupCheck: value.check(
              statedSat: _restored.amountSat,
              isChainSwap: _restored.kind == RestoredSwapKind.crossChain,
            ),
          ),
        );
      case Err(:final failure):
        log.warning('SWAPS: rescue lockup read failed: ${failure.runtimeType}');
        emit(
          state.copyWith(
            lockupStatus: SwapRescueLockupStatus.unavailable,
            lockupCheck: const RescueLockupAmounts().check(
              statedSat: _restored.amountSat,
              isChainSwap: _restored.kind == RestoredSwapKind.crossChain,
            ),
          ),
        );
    }
  }

  Future<void> _loadWallets() async {
    emit(state.copyWith(status: SwapRescueStatus.loading));
    final result = await _getRescueWalletsUsecase.execute(
      actsOnLiquid: _restored.actsOnLiquid,
    );
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: SwapRescueStatus.ready,
            wallets: value,
            selectedWalletId: value.isNotEmpty ? value.first.id : null,
          ),
        );
      case Err(:final failure):
        log.warning(
          'SWAPS: rescue wallets read failed: ${failure.runtimeType}',
        );
        emit(state.copyWith(status: SwapRescueStatus.error, error: failure));
    }
  }

  void selectWallet(String walletId) {
    emit(state.copyWith(selectedWalletId: walletId));
  }

  Future<void> rescue() async {
    final walletId = state.selectedWalletId;
    if (walletId == null) return;
    emit(state.copyWith(status: SwapRescueStatus.rescuing));
    final result = await _rescueSwapUsecase.execute(
      restored: _restored,
      selectedWalletId: walletId,
      confirmedLockupSat: state.lockup.providerLockupSat,
    );
    if (isClosed) return;
    switch (result) {
      case Ok(:final value):
        log.fine(
          'SWAPS: rescue of ${value.id} finished with status '
          '${value.status.name}',
        );
        emit(state.copyWith(status: SwapRescueStatus.success));
      case Err(:final failure):
        emit(state.copyWith(status: SwapRescueStatus.error, error: failure));
    }
  }
}
