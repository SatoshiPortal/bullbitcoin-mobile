import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bloc/bloc.dart';
import 'package:primitives/primitives.dart';

import '../domain/ark_failure.dart';
import '../domain/ark_incoming_payment.dart';
import '../domain/usecases/read_ark_usecase.dart';
import '../domain/usecases/request_ark_receive_usecase.dart';

sealed class ArkReceiveState {
  const ArkReceiveState();
}

final class ArkReceiveEditing extends ArkReceiveState {
  final ArkFailure? failure;
  const ArkReceiveEditing([this.failure]);
}

final class ArkReceiveLoading extends ArkReceiveState {
  const ArkReceiveLoading();
}

final class ArkReceiveReady extends ArkReceiveState {
  final ArkReceiveDestination destination;
  const ArkReceiveReady(this.destination);
}

/// The payment the shown address or invoice was waiting for has arrived.
final class ArkReceiveReceived extends ArkReceiveState {
  final ArkMovement movement;
  const ArkReceiveReceived(this.movement);
}

final class ArkReceiveCubit extends Cubit<ArkReceiveState> {
  final ArkAccountId account;
  final RequestArkReceiveUsecase _request;
  int _epoch = 0;
  bool _requesting = false;
  StreamSubscription<Result<ArkSnapshot, ArkFailure>>? _payments;

  /// The movements that were there before, null until the first reading.
  Set<String>? _seen;
  ArkReceiveCubit(this._request, {required this.account, ReadArkUsecase? read})
    : super(const ArkReceiveEditing()) {
    if (read == null) return;
    _payments = read.watch(account).listen(_observe);
    unawaited(read.execute(account).then(_observe));
  }

  void _observe(Result<ArkSnapshot, ArkFailure> result) {
    if (isClosed || state is ArkReceiveReceived) return;
    if (result case Ok(value: final snapshot)) {
      final seen = _seen;
      final current = state;
      if (seen != null && current is ArkReceiveReady) {
        final payment = arkPaymentFor(
          current.destination,
          snapshot.movements,
          seen: seen,
        );
        if (payment != null) {
          _epoch++;
          emit(ArkReceiveReceived(payment));
          return;
        }
      }
      (_seen ??= {}).addAll(snapshot.movements.map((m) => m.id));
    }
  }

  @override
  Future<void> close() async {
    await _payments?.cancel();
    return super.close();
  }

  void edit() {
    if (isClosed || state is ArkReceiveReceived) return;
    _epoch++;
    if (!_requesting) emit(const ArkReceiveEditing());
  }

  Future<void> request({
    required bool lightning,
    required String amount,
  }) async {
    if (_requesting || isClosed || state is ArkReceiveReceived) return;
    _requesting = true;
    final epoch = ++_epoch;
    emit(const ArkReceiveLoading());
    final result = await _request.execute(
      account,
      lightning: lightning,
      amount: amount,
    );
    _requesting = false;
    if (isClosed) return;
    if (epoch != _epoch) {
      emit(const ArkReceiveEditing());
      return;
    }
    switch (result) {
      case Ok(:final value):
        emit(ArkReceiveReady(value));
      case Err(:final failure):
        emit(ArkReceiveEditing(failure));
    }
  }
}
