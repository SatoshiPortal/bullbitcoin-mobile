import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'exchange_access.dart';
import 'exchange_environment.dart';
import 'exchange_failure.dart';

/// The financial writes that share one gate per account: at most one of them
/// runs at a time, across every flow.
enum FinancialWriteKind {
  orderCreate,
  orderConfirm,
  payin,
  accelerate,
  dcaCreate,
  limitOrderCreate,
  limitOrderCancel,
  withdrawal,
  defaultWalletSave,
  defaultWalletUnset,
  preferenceWrite,
}

/// Why the gate did not run a write. The write was not sent.
@immutable
sealed class WriteGateRefusal {
  const WriteGateRefusal();
}

/// Another financial write of the same account is in flight.
final class WriteGateBusy extends WriteGateRefusal {
  final FinancialWriteKind inFlight;

  const WriteGateBusy(this.inFlight);

  @override
  bool operator ==(Object other) =>
      other is WriteGateBusy && other.inFlight == inFlight;

  @override
  int get hashCode => Object.hash(WriteGateBusy, inFlight);
}

/// One financial write at a time per account. A second write while one is in
/// flight is refused, never queued: the flow shows the refusal and the user
/// decides again.
///
/// Keyed by `session.environment`: one exchange account per environment.
/// Signing into another account of the same environment while a write is in
/// flight keeps the gate held until that write returns.
final class ExchangeWriteGate {
  final _inFlight = <ExchangeEnvironment, FinancialWriteKind>{};

  ExchangeWriteGate();

  /// The write in flight for [environment], if any.
  FinancialWriteKind? inFlight(ExchangeEnvironment environment) =>
      _inFlight[environment];

  /// Runs [write] for [session]'s account unless the gate is held; a held
  /// gate answers [refused] of its refusal instead, in the write's own answer
  /// type, so a write has one answer. An error thrown by [write] releases the
  /// gate and is rethrown.
  Future<A> run<A>(
    ExchangeSession session,
    FinancialWriteKind kind,
    Future<A> Function() write, {
    required A Function(WriteGateRefusal refusal) refused,
  }) async {
    final account = session.environment;
    final busy = _inFlight[account];
    if (busy != null) return refused(WriteGateBusy(busy));
    _inFlight[account] = kind;
    try {
      return await write();
    } finally {
      _inFlight.remove(account);
    }
  }
}

/// The answer of a `Result` write the gate refused.
Result<T, ExchangeGatedWriteFailure> refusedWrite<T>(
  WriteGateRefusal refusal,
) => Err(ExchangeWriteBusyFailure(refusal));
