import 'dart:async';

import 'package:swap_feature/src/domain/entities/swap_wallet.dart';
import 'package:swaps/swaps.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/src/autoswap/domain/usecases/load_autoswap_settings_usecase.dart';
import 'package:swap_feature/src/autoswap/domain/usecases/save_autoswap_settings_usecase.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

@freezed
part 'autoswap_settings_cubit.freezed.dart';
part 'autoswap_settings_state.dart';

class AutoSwapSettingsCubit extends Cubit<AutoSwapSettingsState> {
  final LoadAutoswapSettingsUsecase _loadAutoswapSettingsUsecase;
  final SaveAutoswapSettingsUsecase _saveAutoswapSettingsUsecase;

  StreamSubscription<bool>? _environmentSubscription;
  bool _environmentChanging;
  bool _leaving = false;
  bool _backInProgress = false;
  Timer? _debounce;
  Future<void>? _writes;
  int _formGeneration = 0;
  int _editRevision = 0;
  LiquidNetwork? _network;

  AutoSwapSettingsCubit({
    required this._loadAutoswapSettingsUsecase,
    required this._saveAutoswapSettingsUsecase,
    Stream<bool>? environmentTransitions,
    this._environmentChanging = false,
  }) : super(const AutoSwapSettingsState()) {
    _environmentSubscription = environmentTransitions?.listen((changing) {
      _environmentChanging = changing;
      if (changing) {
        _invalidateForm();
        if (!_leaving) emit(const AutoSwapSettingsState(loading: true));
      } else if (!_leaving) {
        unawaited(loadSettings());
      }
    });
  }

  Future<void> loadSettings() async {
    if (_leaving) return;
    _invalidateForm();
    final generation = _formGeneration;
    emit(
      state.copyWith(
        loading: true,
        saving: false,
        successfullySaved: false,
        failure: null,
        amountThresholdFailure: null,
        triggerBalanceFailure: null,
        feeThresholdFailure: null,
      ),
    );
    if (_environmentChanging) return;

    final result = await _loadAutoswapSettingsUsecase.execute();
    if (_leaving || generation != _formGeneration) return;

    switch (result) {
      case Ok(value: final data):
        final settings = data.settings;
        _network = data.network;
        emit(
          state.copyWith(
            loading: false,
            settings: settings,
            amountThresholdInput: _formatAmount(
              settings.balanceThresholdSats,
              data.bitcoinUnit,
            ),
            triggerBalanceSatsInput: _formatAmount(
              settings.triggerBalanceSats,
              data.bitcoinUnit,
            ),
            feeThresholdInput: settings.feeThresholdPercent.toString(),
            enabledToggle: settings.hasConsent,
            alwaysBlock: settings.alwaysBlock,
            bitcoinUnit: data.bitcoinUnit,
            availableBitcoinWallets: data.bitcoinWallets,
            selectedBitcoinWalletId: data.recipientWalletId,
          ),
        );
      case Err(:final failure):
        emit(AutoSwapSettingsState(failure: failure));
    }
  }

  void scheduleSave({Duration delay = const Duration(milliseconds: 500)}) {
    if (_leaving || _network == null) return;
    _debounce?.cancel();
    _editRevision++;
    _debounce = Timer(delay, () => unawaited(updateSettings()));
  }

  Future<void> updateSettings() async {
    if (_leaving || _environmentChanging) return;
    _debounce?.cancel();
    final revision = ++_editRevision;
    final generation = _formGeneration;
    final network = _network;
    if (network == null) {
      emit(state.copyWith(failure: const AutoswapSettingsUnavailableFailure()));
      return;
    }

    final unit = state.unit;
    final draft = AutoSwap(
      enabled: state.enabledToggle,
      balanceThresholdSats: _toSats(state.amountThresholdInput ?? '0', unit),
      triggerBalanceSats: _toSats(state.triggerBalanceSatsInput ?? '0', unit),
      feeThresholdPercent: _toFeePercent(state.feeThresholdInput ?? ''),
      alwaysBlock: state.alwaysBlock,
      recipientWalletId: state.selectedBitcoinWalletId,
      // Saving enabled settings is the user's explicit consent to run.
      showWarning: false,
    );
    bool canCommit() => !_leaving && generation == _formGeneration;
    emit(
      state.copyWith(
        saving: true,
        successfullySaved: false,
        failure: null,
        amountThresholdFailure: null,
        triggerBalanceFailure: null,
        feeThresholdFailure: null,
      ),
    );

    final write = (_writes ?? Future<void>.value()).then((_) async {
      if (!canCommit() || revision != _editRevision) return;
      final result = await _saveAutoswapSettingsUsecase.execute(
        draft,
        network: network,
        canCommit: canCommit,
      );
      if (!canCommit() || revision != _editRevision) return;
      switch (result) {
        case Ok():
          emit(
            state.copyWith(
              saving: false,
              successfullySaved: true,
              settings: draft,
            ),
          );
        case Err(:final failure):
          emit(_withFailurePlaced(failure));
      }
    });
    _writes = write;
    try {
      await write;
    } finally {
      if (identical(_writes, write)) _writes = null;
    }
  }

  void _invalidateForm() {
    _debounce?.cancel();
    _network = null;
    _formGeneration++;
  }

  void leave() {
    _leaving = true;
    _invalidateForm();
  }

  bool get hasPendingSave => _writes != null || (_debounce?.isActive ?? false);

  /// Flush only this form's edits before Back. Invalidation during a network
  /// transition or disposal still revokes the writes that have not committed.
  Future<bool> leaveAfterCurrentWrite() async {
    if (_leaving || _backInProgress) return false;
    _backInProgress = true;
    final generation = _formGeneration;
    try {
      while (!_leaving && generation == _formGeneration) {
        if (_debounce?.isActive == true) {
          await updateSettings();
        } else if (_writes case final write?) {
          await write;
        } else {
          break;
        }
      }
      if (_leaving) return false;
      leave();
      return true;
    } finally {
      _backInProgress = false;
    }
  }

  @override
  Future<void> close() async {
    leave();
    await _environmentSubscription?.cancel();
    try {
      await _writes;
    } finally {
      await super.close();
    }
  }

  /// Puts a failure next to the field it is about, so the form can render it
  /// inline. Anything not field-specific goes to the shared slot.
  AutoSwapSettingsState _withFailurePlaced(AutoswapFailure failure) =>
      switch (failure) {
        AutoswapBalanceThresholdTooLowFailure() => state.copyWith(
          saving: false,
          amountThresholdFailure: failure,
        ),
        AutoswapTriggerBalanceTooLowFailure() => state.copyWith(
          saving: false,
          triggerBalanceFailure: failure,
        ),
        AutoswapFeeThresholdTooHighFailure() => state.copyWith(
          saving: false,
          feeThresholdFailure: failure,
        ),
        _ => state.copyWith(saving: false, failure: failure),
      };

  void onAmountThresholdChanged(String value) {
    // Remove decimal points if unit is sats
    final sanitizedValue = state.bitcoinUnit == BitcoinUnit.sats
        ? value.replaceAll(RegExp(r'[^\d]'), '')
        : value;
    final unit = state.unit;

    // Only nag once something has actually been entered: an empty or zero
    // field is still being typed, not yet wrong.
    final amountSats = _toSats(sanitizedValue, unit);
    final triggerSats = _toSats(state.triggerBalanceSatsInput ?? '', unit);

    emit(
      state.copyWith(
        amountThresholdInput: sanitizedValue,
        amountThresholdFailure:
            amountSats > 0 && AutoSwap.isBalanceThresholdTooLow(amountSats)
            ? const AutoswapBalanceThresholdTooLowFailure(
                AutoSwap.minimumBalanceThresholdSats,
              )
            : null,
        triggerBalanceFailure:
            amountSats > 0 &&
                triggerSats > 0 &&
                AutoSwap.isTriggerBalanceTooLow(
                  balanceThresholdSats: amountSats,
                  triggerBalanceSats: triggerSats,
                )
            ? const AutoswapTriggerBalanceTooLowFailure()
            : null,
      ),
    );
  }

  void onTriggerBalanceChanged(String value) {
    final sanitizedValue = state.bitcoinUnit == BitcoinUnit.sats
        ? value.replaceAll(RegExp(r'[^\d]'), '')
        : value;
    final unit = state.unit;

    final triggerSats = _toSats(sanitizedValue, unit);
    final amountSats = _toSats(state.amountThresholdInput ?? '', unit);

    emit(
      state.copyWith(
        triggerBalanceSatsInput: sanitizedValue,
        triggerBalanceFailure:
            triggerSats > 0 &&
                amountSats > 0 &&
                AutoSwap.isTriggerBalanceTooLow(
                  balanceThresholdSats: amountSats,
                  triggerBalanceSats: triggerSats,
                )
            ? const AutoswapTriggerBalanceTooLowFailure()
            : null,
      ),
    );
  }

  void onFeeThresholdChanged(String value) {
    final sanitizedValue = value.replaceAll(',', '.');
    if (!RegExp(r'^\d*(\.\d*)?$').hasMatch(sanitizedValue)) return;
    emit(
      state.copyWith(
        feeThresholdInput: sanitizedValue,
        feeThresholdFailure: null,
      ),
    );
  }

  void onEnabledToggleChanged(bool value) {
    emit(state.copyWith(enabledToggle: value));

    // Disabling is saved immediately without validating the inactive form.
    if (!value) unawaited(updateSettings());
  }

  void onInfoToggleChanged() {
    emit(state.copyWith(showInfo: !state.showInfo));
  }

  void onAlwaysBlockToggleChanged(bool value) {
    emit(state.copyWith(alwaysBlock: value));
  }

  bool onWalletSelected(String? walletId) {
    if (_leaving ||
        _network == null ||
        (walletId != null &&
            !state.availableBitcoinWallets.any(
              (wallet) => wallet.id == walletId,
            ))) {
      return false;
    }
    emit(
      state.copyWith(
        selectedBitcoinWalletId: walletId,
        // Clear any previous failure when a wallet is selected
        failure: null,
      ),
    );
    return true;
  }

  /// Binds the picker callback to the form that supplied its choices.
  Future<void> Function(String) walletPickerCallback() {
    final generation = _formGeneration;
    return (walletId) async {
      if (generation == _formGeneration && onWalletSelected(walletId)) {
        await updateSettings();
      }
    };
  }

  void toggleBitcoinUnit() {
    emit(state.toggleBitcoinUnit());
  }

  static int _toSats(String input, BitcoinUnit unit) => unit == BitcoinUnit.btc
      ? ConvertAmount.btcToSats(double.tryParse(input) ?? 0)
      : int.tryParse(input) ?? 0;

  static double _toFeePercent(String input) =>
      double.tryParse(input) ?? AutoSwap.defaultFeeThresholdPercent;

  static String _formatAmount(int sats, BitcoinUnit unit) =>
      unit == BitcoinUnit.btc
      ? ConvertAmount.satsToBtc(sats).toString()
      : sats.toString();
}
