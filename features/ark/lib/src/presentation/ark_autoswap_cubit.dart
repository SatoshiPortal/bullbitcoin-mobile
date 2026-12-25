import 'package:ark/ark.dart';
import 'package:bloc/bloc.dart';
import 'package:primitives/primitives.dart';

import '../domain/ark_autoswap_settings.dart';
import '../domain/ark_failure.dart';
import '../domain/repositories/ark_autoswap_repository.dart';

final class ArkAutoswapState {
  final bool loaded;
  final bool saving;

  /// Null until the user has made a choice.
  final ArkAutoswapSettings? settings;
  final List<ArkAutoswapWallet> wallets;
  final ArkFailure? failure;
  const ArkAutoswapState({
    this.loaded = false,
    this.saving = false,
    this.settings,
    this.wallets = const [],
    this.failure,
  });
}

final class ArkAutoswapCubit extends Cubit<ArkAutoswapState> {
  final ArkAutoswapRepository _repository;
  final Future<Result<List<ArkAutoswapWallet>, ArkFailure>> Function()?
  _readWallets;
  final ArkAccountId account;
  ArkAutoswapCubit(this._repository, this._readWallets, {required this.account})
    : super(const ArkAutoswapState());

  Future<void> load() async {
    final settings = await _repository.settings(account);
    final wallets = await _readWallets?.call() ?? const Ok([]);
    if (isClosed) return;
    switch ((settings, wallets)) {
      case (Ok(value: final settings), Ok(value: final wallets)):
        emit(
          ArkAutoswapState(loaded: true, settings: settings, wallets: wallets),
        );
      case (Err(:final failure), _) || (_, Err(:final failure)):
        emit(ArkAutoswapState(failure: failure));
    }
  }

  /// The user agreed to the notice that states the default amounts. An earlier choice is kept.
  Future<void> acceptDefaults() async {
    if (!state.loaded) await load();
    if (!isClosed && state.loaded && state.settings == null) {
      await save(const ArkAutoswapSettings(enabled: true));
    }
  }

  Future<bool> setEnabled(bool enabled) => save(
    (state.settings ?? const ArkAutoswapSettings(enabled: false)).withEnabled(
      enabled,
    ),
  );

  Future<bool> save(ArkAutoswapSettings settings) async {
    if (isClosed || !state.loaded || state.saving) return false;
    if (settings.enabled && settings.violation != null) return false;
    final before = state;
    ArkAutoswapState next({
      bool saving = false,
      ArkAutoswapSettings? settings,
      ArkFailure? failure,
    }) => ArkAutoswapState(
      loaded: true,
      saving: saving,
      settings: settings ?? before.settings,
      wallets: before.wallets,
      failure: failure,
    );
    emit(next(saving: true));
    final saved = await _repository.saveSettings(account, settings);
    if (isClosed) return false;
    switch (saved) {
      case Ok():
        emit(next(settings: settings));
        return true;
      case Err(:final failure):
        emit(next(failure: failure));
        return false;
    }
  }
}
