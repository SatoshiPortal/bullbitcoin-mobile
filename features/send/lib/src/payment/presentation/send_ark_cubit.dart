import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart';

import '../domain/usecases/recognize_ark_address_usecase.dart';

import 'package:send/send.dart';

sealed class SendArkState {
  const SendArkState();
}

final class SendArkHidden extends SendArkState {
  const SendArkHidden();
}

final class SendArkLoading extends SendArkState {
  const SendArkLoading();
}

final class SendArkReady extends SendArkState {
  final SendArkRequest request;
  const SendArkReady(this.request);
}

final class SendArkUnavailable extends SendArkState {
  final SendFailure failure;
  const SendArkUnavailable(this.failure);
}

final class SendArkCubit extends Cubit<SendArkState> {
  final RecognizeArkAddressUsecase _recognize;
  final ValueListenable<bool>? _availability;
  ({String input, Network? network, bool restricted})? _lastRequest;
  int _epoch = 0;
  SendArkCubit(RecognizeArkAddressUsecase? recognize, {this._availability})
    : _recognize = recognize ?? const RecognizeArkAddressUsecase(null),
      super(const SendArkHidden()) {
    _availability?.addListener(_availabilityChanged);
  }

  void _availabilityChanged() {
    final request = _lastRequest;
    if (request != null) unawaited(_resolve(request));
  }

  @override
  Future<void> close() {
    _availability?.removeListener(_availabilityChanged);
    return super.close();
  }

  Future<void> resolve({
    required String input,
    required Network? network,
    required bool coinControl,
    required bool sweep,
    required bool silentPayments,
    required bool multipleRecipients,
  }) async {
    final request = (
      input: input,
      network: network,
      restricted: coinControl || sweep || silentPayments || multipleRecipients,
    );
    _lastRequest = request;
    await _resolve(request);
  }

  Future<void> _resolve(
    ({String input, Network? network, bool restricted}) request,
  ) async {
    if (isClosed) return;
    final epoch = ++_epoch;
    final usecase = _recognize;
    final (:input, :network, :restricted) = request;
    if (_availability?.value == false ||
        network == null ||
        !usecase.recognizes(input, network)) {
      emit(const SendArkHidden());
      return;
    }
    emit(const SendArkLoading());
    final result = await usecase.execute(
      input: input,
      network: network,
      restricted: restricted,
    );
    if (isClosed || epoch != _epoch) return;
    switch (result) {
      case Ok(value: null):
        emit(const SendArkHidden());
      case Ok(value: final request?):
        emit(SendArkReady(request));
      case Err(:final failure):
        emit(SendArkUnavailable(failure));
    }
  }
}
