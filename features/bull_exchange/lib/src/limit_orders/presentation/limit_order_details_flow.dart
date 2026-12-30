import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';

import 'limit_order_cancel.dart';

/// One limit order's details and its cancel: load → shown (with the cancel
/// step) → closed. Leaving says whether the order changed, so the list
/// that opened it reads again (LIM-3, LIM-5).
@immutable
sealed class LimitDetailsState {
  const LimitDetailsState();
}

final class DetailsLoading extends LimitDetailsState {
  final ExchangeSession session;
  final String orderId;
  final int attempt;

  /// The opener's copy of the order is known to be out of date.
  final bool stale;

  const DetailsLoading(
    this.session,
    this.orderId,
    this.attempt, {
    this.stale = false,
  });

  @override
  bool operator ==(Object other) =>
      other is DetailsLoading &&
      other.session == session &&
      other.orderId == orderId &&
      other.attempt == attempt &&
      other.stale == stale;

  @override
  int get hashCode =>
      Object.hash(DetailsLoading, session, orderId, attempt, stale);
}

/// The read failed (or the order is not found); Retry reads again.
final class DetailsFailed extends LimitDetailsState {
  final ExchangeSession session;
  final String orderId;
  final int attempt;
  final ReadProblem problem;

  /// The opener's copy of the order is known to be out of date.
  final bool stale;

  const DetailsFailed(
    this.session,
    this.orderId,
    this.attempt,
    this.problem, {
    this.stale = false,
  });

  @override
  bool operator ==(Object other) =>
      other is DetailsFailed &&
      other.session == session &&
      other.orderId == orderId &&
      other.attempt == attempt &&
      other.problem == problem &&
      other.stale == stale;

  @override
  int get hashCode =>
      Object.hash(DetailsFailed, session, orderId, attempt, problem, stale);
}

final class DetailsShown extends LimitDetailsState {
  final ExchangeSession session;

  /// Never [CancelSessionEnded]: that ends the flow.
  final LimitCancelState cancel;

  /// The opener's copy of the order is known to be out of date: the refresh
  /// read something else than what the opener's row shows.
  final bool stale;

  const DetailsShown(this.session, this.cancel, {this.stale = false});

  LimitOrder get order => cancel.order;

  @override
  bool operator ==(Object other) =>
      other is DetailsShown &&
      other.session == session &&
      other.cancel == cancel &&
      other.stale == stale;

  @override
  int get hashCode => Object.hash(DetailsShown, session, cancel, stale);
}

/// The session the details opened with ended. The only exit is Close.
final class DetailsSessionEnded extends LimitDetailsState {
  final bool changed;

  const DetailsSessionEnded({required this.changed});

  @override
  bool operator ==(Object other) =>
      other is DetailsSessionEnded && other.changed == changed;

  @override
  int get hashCode => Object.hash(DetailsSessionEnded, changed);
}

/// The user left; [changed] when the order was cancelled here.
final class DetailsClosed extends LimitDetailsState {
  final bool changed;

  const DetailsClosed({required this.changed});

  @override
  bool operator ==(Object other) =>
      other is DetailsClosed && other.changed == changed;

  @override
  int get hashCode => Object.hash(DetailsClosed, changed);
}

@immutable
sealed class LimitDetailsEvent {
  const LimitDetailsEvent();
}

final class DetailsLoaded extends LimitDetailsEvent {
  final int attempt;
  final ExchangeRead<LimitOrder> read;

  const DetailsLoaded(this.attempt, this.read);
}

/// Retry of a failed read, or Check again of an unverified cancel.
final class DetailsRetryPressed extends LimitDetailsEvent {
  const DetailsRetryPressed();
}

final class DetailsCancelChanged extends LimitDetailsEvent {
  final LimitCancelEvent event;

  const DetailsCancelChanged(this.event);
}

/// App bar, system Back or Done.
final class DetailsBackPressed extends LimitDetailsEvent {
  const DetailsBackPressed();
}

final class DetailsSessionChanged extends LimitDetailsEvent {
  final ExchangeSession? session;

  const DetailsSessionChanged(this.session);
}

@immutable
sealed class LimitDetailsEffect {
  const LimitDetailsEffect();
}

final class DetailsRead extends LimitDetailsEffect {
  final String orderId;
  final int attempt;

  const DetailsRead(this.orderId, this.attempt);

  @override
  bool operator ==(Object other) =>
      other is DetailsRead &&
      other.orderId == orderId &&
      other.attempt == attempt;

  @override
  int get hashCode => Object.hash(DetailsRead, orderId, attempt);
}

final class DetailsCancelEffect extends LimitDetailsEffect {
  final LimitCancelEffect effect;

  const DetailsCancelEffect(this.effect);

  @override
  bool operator ==(Object other) =>
      other is DetailsCancelEffect && other.effect == effect;

  @override
  int get hashCode => Object.hash(DetailsCancelEffect, effect);
}

typedef LimitDetailsNext = StepNext<LimitDetailsState, LimitDetailsEffect>;

/// The details of [orderId] for [session]; without one they have ended.
///
/// The order the opener already holds ([known]: the one just created, or the
/// list's row) is shown at once while a read refreshes it, so the details
/// never wait on the network to appear. Only the fresh read enables Cancel.
LimitDetailsNext limitDetailsStart(
  ExchangeSession? session,
  String orderId, {
  LimitOrder? known,
}) => switch ((session, known)) {
  (final session?, final order?) when order.id == orderId => LimitDetailsNext(
    DetailsShown(session, CancelAwaitingRead(order, 1)),
    [DetailsRead(orderId, 1)],
  ),
  (final session?, _) => LimitDetailsNext(DetailsLoading(session, orderId, 1), [
    DetailsRead(orderId, 1),
  ]),
  (null, _) => const LimitDetailsNext(DetailsSessionEnded(changed: false)),
};

/// Whether the opener must read its orders again: the order was cancelled
/// here, or the refresh contradicted the copy the details opened with.
bool _changed(LimitDetailsState state) => switch (state) {
  DetailsShown(cancel: CancelDone()) => true,
  DetailsSessionEnded(:final changed) ||
  DetailsClosed(:final changed) => changed,
  DetailsShown(:final stale) ||
  DetailsLoading(:final stale) ||
  DetailsFailed(:final stale) => stale,
};

/// Whether [fresh] differs from [known] in what the opener's row shows.
bool _rowChanged(LimitOrder known, LimitOrder fresh) =>
    fresh.status != known.status ||
    fresh.limitPrice != known.limitPrice ||
    fresh.fiatAmount != known.fiatAmount ||
    fresh.currencyCode != known.currencyCode;

ExchangeSession? _sessionOf(LimitDetailsState state) => switch (state) {
  DetailsLoading(:final session) ||
  DetailsFailed(:final session) ||
  DetailsShown(:final session) => session,
  DetailsSessionEnded() || DetailsClosed() => null,
};

LimitDetailsNext _cancelNext(
  ExchangeSession session,
  LimitCancelNext next, {
  required bool stale,
}) => switch (next.state) {
  // The cancel may have gone through: the list reads again.
  CancelSessionEnded() => LimitDetailsNext(
    const DetailsSessionEnded(changed: true),
  ),
  CancelAwaitingRead() ||
  CancelIdle() ||
  CancelSending() ||
  CancelChecking() ||
  CancelUnverified() ||
  CancelDone() => LimitDetailsNext(
    DetailsShown(session, next.state, stale: stale),
    [for (final effect in next.effects) DetailsCancelEffect(effect)],
  ),
};

LimitDetailsNext transitionLimitDetails(
  LimitDetailsState state,
  LimitDetailsEvent event,
) {
  if (event case DetailsSessionChanged(:final session)) {
    final current = _sessionOf(state);
    return current != null && current != session
        ? LimitDetailsNext(DetailsSessionEnded(changed: _changed(state)))
        : LimitDetailsNext.stay(state);
  }
  return switch ((state, event)) {
    (
      DetailsLoading(
        :final session,
        :final orderId,
        :final attempt,
        :final stale,
      ),
      DetailsLoaded(attempt: final answered, :final read),
    )
        when answered == attempt =>
      switch (read) {
        ReadGot(value: final order) => LimitDetailsNext(
          DetailsShown(session, CancelIdle(order), stale: stale),
        ),
        ReadSessionRejected() => LimitDetailsNext(
          DetailsSessionEnded(changed: stale),
        ),
        ReadMissing() ||
        ReadUnreachable() ||
        ReadMalformed() => LimitDetailsNext(
          DetailsFailed(
            session,
            orderId,
            attempt,
            ReadProblem.of(read)!,
            stale: stale,
          ),
        ),
      },
    (DetailsLoading() || DetailsFailed(), DetailsBackPressed()) =>
      LimitDetailsNext(DetailsClosed(changed: _changed(state))),
    (
      DetailsLoading(),
      DetailsLoaded() || DetailsRetryPressed() || DetailsCancelChanged(),
    ) =>
      LimitDetailsNext.stay(state),
    (
      DetailsFailed(
        :final session,
        :final orderId,
        :final attempt,
        :final stale,
      ),
      DetailsRetryPressed(),
    ) =>
      LimitDetailsNext(
        DetailsLoading(session, orderId, attempt + 1, stale: stale),
        [DetailsRead(orderId, attempt + 1)],
      ),
    (DetailsFailed(), DetailsLoaded() || DetailsCancelChanged()) =>
      LimitDetailsNext.stay(state),
    (
      DetailsShown(:final session, :final cancel, :final stale),
      DetailsCancelChanged(:final event),
    ) =>
      _stepped(
        state,
        transitionLimitCancel(cancel, event),
        cancel,
        session,
        stale: stale,
      ),
    (
      DetailsShown(
        :final session,
        :final stale,
        cancel: CancelAwaitingRead(
          :final order,
          :final readAttempt,
          problem: ReadProblem(),
        ),
      ),
      DetailsRetryPressed(),
    ) =>
      LimitDetailsNext(
        DetailsShown(
          session,
          CancelAwaitingRead(order, readAttempt + 1),
          stale: stale,
        ),
        [DetailsRead(order.id, readAttempt + 1)],
      ),
    (
      DetailsShown(:final session, :final cancel, :final stale),
      DetailsRetryPressed(),
    ) =>
      _stepped(
        state,
        transitionLimitCancel(cancel, const CancelRetryPressed()),
        cancel,
        session,
        stale: stale,
      ),
    (DetailsShown(:final cancel), DetailsBackPressed()) =>
      limitCancelRunning(cancel)
          ? LimitDetailsNext.stay(state)
          : LimitDetailsNext(DetailsClosed(changed: _changed(state))),
    // The initial read replaces the display seed. A failed read leaves the
    // seed visible and read-only; missing or rejected ends what is shown.
    (
      DetailsShown(
        :final session,
        :final stale,
        cancel: CancelAwaitingRead(
          :final order,
          :final readAttempt,
          problem: null,
        ),
      ),
      DetailsLoaded(:final attempt, :final read),
    )
        when attempt == readAttempt =>
      switch (read) {
        ReadGot(value: final fresh) when fresh.id == order.id =>
          LimitDetailsNext(
            DetailsShown(
              session,
              CancelIdle(fresh),
              stale: stale || _rowChanged(order, fresh),
            ),
          ),
        ReadMissing() => LimitDetailsNext(
          DetailsFailed(
            session,
            order.id,
            attempt,
            const ReadProblemMissing(),
            stale: true,
          ),
        ),
        ReadSessionRejected() => LimitDetailsNext(
          DetailsSessionEnded(changed: stale),
        ),
        ReadGot() || ReadUnreachable() || ReadMalformed() => LimitDetailsNext(
          DetailsShown(
            session,
            CancelAwaitingRead(
              order,
              attempt,
              problem: ReadProblem.of(read) ?? const ReadProblemMalformed(),
            ),
            stale: stale,
          ),
        ),
      },
    (DetailsShown(), DetailsLoaded()) => LimitDetailsNext.stay(state),
    (DetailsSessionEnded(:final changed), DetailsBackPressed()) =>
      LimitDetailsNext(DetailsClosed(changed: changed)),
    (
      DetailsSessionEnded(),
      DetailsLoaded() || DetailsRetryPressed() || DetailsCancelChanged(),
    ) =>
      LimitDetailsNext.stay(state),
    (
      DetailsClosed(),
      DetailsLoaded() ||
          DetailsRetryPressed() ||
          DetailsCancelChanged() ||
          DetailsBackPressed(),
    ) =>
      LimitDetailsNext.stay(state),
    (
      DetailsLoading() ||
          DetailsFailed() ||
          DetailsShown() ||
          DetailsSessionEnded() ||
          DetailsClosed(),
      DetailsSessionChanged(),
    ) =>
      LimitDetailsNext.stay(state),
  };
}

LimitDetailsNext _stepped(
  LimitDetailsState state,
  LimitCancelNext next,
  LimitCancelState current,
  ExchangeSession session, {
  required bool stale,
}) => identical(next.state, current) && next.effects.isEmpty
    ? LimitDetailsNext.stay(state)
    : _cancelNext(session, next, stale: stale);
