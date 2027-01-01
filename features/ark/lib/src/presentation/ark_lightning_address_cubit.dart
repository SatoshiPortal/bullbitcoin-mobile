import 'package:ark/ark.dart';
import 'package:bloc/bloc.dart';
import 'package:primitives/primitives.dart';

import '../domain/ark_failure.dart';
import '../domain/ark_lightning_address.dart';

final class ArkLightningAddressState {
  /// False until it is known whether the account has an address.
  final bool loaded;
  final bool saving;

  /// Null while the account has none.
  final String? address;
  final ArkLightningAddressRefused? refusal;
  final ArkFailure? failure;
  const ArkLightningAddressState({
    this.loaded = false,
    this.saving = false,
    this.address,
    this.refusal,
    this.failure,
  });
}

final class ArkLightningAddressCubit extends Cubit<ArkLightningAddressState> {
  final ArkLightningAddressPort _port;
  final ArkAccountId account;
  ArkLightningAddressCubit(this._port, {required this.account})
    : super(const ArkLightningAddressState());

  String get domain => _port.domain;

  Future<void> load() async {
    final read = await _port.read(account);
    if (isClosed) return;
    emit(switch (read) {
      Ok(:final value) => ArkLightningAddressState(
        loaded: true,
        address: value,
      ),
      Err(:final failure) => ArkLightningAddressState(failure: failure),
    });
  }

  Future<void> register(String handle) async {
    if (isClosed || !state.loaded || state.saving || state.address != null) {
      return;
    }
    emit(const ArkLightningAddressState(loaded: true, saving: true));
    final outcome = await _port.register(account, handle);
    if (isClosed) return;
    emit(switch (outcome) {
      Ok(value: ArkLightningAddressRegistered(:final address)) =>
        ArkLightningAddressState(loaded: true, address: address),
      Ok(value: final ArkLightningAddressRefused refusal) =>
        ArkLightningAddressState(loaded: true, refusal: refusal),
      Err(:final failure) => ArkLightningAddressState(
        loaded: true,
        failure: failure,
      ),
    });
  }
}
