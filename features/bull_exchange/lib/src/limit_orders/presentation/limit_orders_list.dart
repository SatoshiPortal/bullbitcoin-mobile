import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';

/// The dashboard's active limit orders and "cancel all" (LIM-7). Loads and
/// the cancel-all share one attempt counter: an answer of an older attempt,
/// such as a list read that started before a cancel-all, is a stay.
@immutable
sealed class LimitOrdersListState {
  const LimitOrdersListState();

  int get attempt;
}

/// Why the shown list may not be current.
@immutable
sealed class LimitListProblem {
  const LimitListProblem();
}

/// The last refresh failed; the orders shown are the previous read.
final class ListRefreshFailed extends LimitListProblem {
  final ReadProblem problem;

  const ListRefreshFailed(this.problem);

  @override
  bool operator ==(Object other) =>
      other is ListRefreshFailed && other.problem == problem;

  @override
  int get hashCode => Object.hash(ListRefreshFailed, problem);
}

/// The write gate refused the cancel-all; nothing was sent.
final class ListCancelAllRefused extends LimitListProblem {
  final WriteGateRefusal refusal;

  const ListCancelAllRefused(this.refusal);

  @override
  bool operator ==(Object other) =>
      other is ListCancelAllRefused && other.refusal == refusal;

  @override
  int get hashCode => Object.hash(ListCancelAllRefused, refusal);
}

/// The cancel-all did not answer that it cancelled; the list read after it
/// still holds active orders.
final class ListCancelAllNotApplied extends LimitListProblem {
  const ListCancelAllNotApplied();

  @override
  bool operator ==(Object other) => other is ListCancelAllNotApplied;

  @override
  int get hashCode => (ListCancelAllNotApplied).hashCode;
}

/// The first read, nothing to show yet.
final class ListLoading extends LimitOrdersListState {
  @override
  final int attempt;

  const ListLoading(this.attempt);

  @override
  bool operator ==(Object other) =>
      other is ListLoading && other.attempt == attempt;

  @override
  int get hashCode => Object.hash(ListLoading, attempt);
}

/// Nothing could be read; Retry reads again.
final class ListFailed extends LimitOrdersListState {
  @override
  final int attempt;
  final ReadProblem problem;

  const ListFailed(this.attempt, this.problem);

  @override
  bool operator ==(Object other) =>
      other is ListFailed &&
      other.attempt == attempt &&
      other.problem == problem;

  @override
  int get hashCode => Object.hash(ListFailed, attempt, problem);
}

/// The account's session was refused; Retry reads again.
final class ListSignedOut extends LimitOrdersListState {
  @override
  final int attempt;

  const ListSignedOut(this.attempt);

  @override
  bool operator ==(Object other) =>
      other is ListSignedOut && other.attempt == attempt;

  @override
  int get hashCode => Object.hash(ListSignedOut, attempt);
}

final class ListShown extends LimitOrdersListState {
  final List<LimitOrder> orders;
  @override
  final int attempt;
  final LimitListProblem? problem;
  final LimitOrderActiveSnapshot? authorization;

  const ListShown(
    this.orders,
    this.attempt, {
    this.problem,
    this.authorization,
  });

  bool get canCreate => authorization?.canCreate ?? false;
  bool get canCancelAll => authorization?.canCancelAll ?? false;
  bool get authorizationUnavailable =>
      authorization?.hasUnresolvedContradiction ?? true;

  @override
  bool operator ==(Object other) =>
      other is ListShown &&
      identical(other.orders, orders) &&
      other.attempt == attempt &&
      other.problem == problem &&
      other.authorization == authorization;

  @override
  int get hashCode =>
      Object.hash(ListShown, orders.length, attempt, problem, authorization);
}

/// Reading again with [orders] still shown. [pending] is shown with the
/// read's orders if they are not empty (a cancel-all that did not answer).
/// [created] when an order was just placed: the [orders] shown are then
/// known to miss it, where any other read (a notification, a cancel-all)
/// leaves them as the best known.
final class ListRefreshing extends LimitOrdersListState {
  final List<LimitOrder> orders;
  @override
  final int attempt;
  final LimitListProblem? pending;
  final bool created;

  const ListRefreshing(
    this.orders,
    this.attempt, {
    this.pending,
    this.created = false,
  });

  @override
  bool operator ==(Object other) =>
      other is ListRefreshing &&
      identical(other.orders, orders) &&
      other.attempt == attempt &&
      other.pending == pending &&
      other.created == created;

  @override
  int get hashCode =>
      Object.hash(ListRefreshing, orders.length, attempt, pending, created);
}

final class ListCancellingAll extends LimitOrdersListState {
  final List<LimitOrder> orders;
  @override
  final int attempt;

  const ListCancellingAll(this.orders, this.attempt);

  @override
  bool operator ==(Object other) =>
      other is ListCancellingAll &&
      identical(other.orders, orders) &&
      other.attempt == attempt;

  @override
  int get hashCode => Object.hash(ListCancellingAll, orders.length, attempt);
}

/// What a cancel-all answered, closed.
@immutable
sealed class LimitCancelAllAnswer {
  const LimitCancelAllAnswer();
}

final class CancelAllDone extends LimitCancelAllAnswer {
  const CancelAllDone();
}

final class CancelAllGateRefused extends LimitCancelAllAnswer {
  final WriteGateRefusal refusal;

  const CancelAllGateRefused(this.refusal);
}

/// Anything else: some or all orders may be cancelled.
final class CancelAllUnsure extends LimitCancelAllAnswer {
  const CancelAllUnsure();
}

final class CancelAllSessionRejected extends LimitCancelAllAnswer {
  const CancelAllSessionRejected();
}

@immutable
sealed class LimitOrdersListEvent {
  const LimitOrdersListEvent();
}

final class ListLoaded extends LimitOrdersListEvent {
  final int attempt;
  final ExchangeRead<LimitOrderActiveSnapshot> read;

  const ListLoaded(this.attempt, this.read);
}

final class ListCacheLoaded extends LimitOrdersListEvent {
  final int attempt;
  final List<LimitOrder> orders;

  const ListCacheLoaded(this.attempt, this.orders);
}

/// A limit-order notification, the dashboard's refresh, or a return from
/// a create or details that changed something.
final class ListRefreshRequested extends LimitOrdersListEvent {
  /// An order was just placed, so the list shown is known to miss it.
  final bool created;

  const ListRefreshRequested({this.created = false});
}

final class ListRetryPressed extends LimitOrdersListEvent {
  const ListRetryPressed();
}

/// The user confirmed the cancel-all dialog.
final class ListCancelAllPressed extends LimitOrdersListEvent {
  const ListCancelAllPressed();
}

final class ListCancelAllAnswered extends LimitOrdersListEvent {
  final int attempt;
  final LimitCancelAllAnswer answer;

  const ListCancelAllAnswered(this.attempt, this.answer);
}

@immutable
sealed class LimitOrdersListEffect {
  const LimitOrdersListEffect();
}

final class ListFetchCache extends LimitOrdersListEffect {
  final int attempt;

  const ListFetchCache(this.attempt);
}

final class ListFetch extends LimitOrdersListEffect {
  final int attempt;

  const ListFetch(this.attempt);

  @override
  bool operator ==(Object other) =>
      other is ListFetch && other.attempt == attempt;

  @override
  int get hashCode => Object.hash(ListFetch, attempt);
}

final class ListCancelAll extends LimitOrdersListEffect {
  final int attempt;

  const ListCancelAll(this.attempt);

  @override
  bool operator ==(Object other) =>
      other is ListCancelAll && other.attempt == attempt;

  @override
  int get hashCode => Object.hash(ListCancelAll, attempt);
}

typedef LimitOrdersListNext =
    StepNext<LimitOrdersListState, LimitOrdersListEffect>;

const limitOrdersListStart = LimitOrdersListNext(ListLoading(1), [
  ListFetchCache(1),
]);

LimitOrdersListNext _refresh(
  List<LimitOrder> orders,
  int attempt, {
  LimitListProblem? pending,
  bool created = false,
}) => LimitOrdersListNext(
  ListRefreshing(orders, attempt + 1, pending: pending, created: created),
  [ListFetch(attempt + 1)],
);

LimitOrdersListNext _reload(int attempt) =>
    LimitOrdersListNext(ListLoading(attempt + 1), [ListFetch(attempt + 1)]);

LimitOrdersListNext transitionLimitOrdersList(
  LimitOrdersListState state,
  LimitOrdersListEvent event,
) => switch ((state, event)) {
  (
    ListLoading(:final attempt),
    ListCacheLoaded(attempt: final answered, :final orders),
  )
      when answered == attempt =>
    LimitOrdersListNext(
      orders.isEmpty ? state : ListRefreshing(orders, attempt),
      [ListFetch(attempt)],
    ),
  (_, ListCacheLoaded()) => LimitOrdersListNext.stay(state),
  (
    ListLoading(:final attempt),
    ListLoaded(attempt: final answered, :final read),
  )
      when answered == attempt =>
    LimitOrdersListNext(switch (read) {
      ReadGot(:final value) => ListShown(
        value.orders,
        attempt,
        authorization: value,
      ),
      ReadSessionRejected() => ListSignedOut(attempt),
      ReadMissing() => ListFailed(attempt, const ReadProblemMissing()),
      ReadUnreachable(:final isNetwork) => ListFailed(
        attempt,
        ReadProblemUnreachable(isNetwork: isNetwork),
      ),
      ReadMalformed() => ListFailed(attempt, const ReadProblemMalformed()),
    }),
  (
    ListLoading(),
    ListLoaded() ||
        ListRefreshRequested() ||
        ListRetryPressed() ||
        ListCancelAllPressed() ||
        ListCancelAllAnswered(),
  ) =>
    LimitOrdersListNext.stay(state),
  (
    ListFailed(:final attempt) || ListSignedOut(:final attempt),
    ListRetryPressed() || ListRefreshRequested(),
  ) =>
    _reload(attempt),
  (
    ListFailed() || ListSignedOut(),
    ListLoaded() || ListCancelAllPressed() || ListCancelAllAnswered(),
  ) =>
    LimitOrdersListNext.stay(state),
  // An empty list whose read failed is not known to be empty: reading it
  // again loads, where a refresh would show "none open" meanwhile.
  (
    ListShown(orders: [], :final attempt, problem: ListRefreshFailed()),
    ListRetryPressed() || ListRefreshRequested(),
  ) =>
    _reload(attempt),
  (
    ListShown(:final orders, :final attempt),
    ListRefreshRequested(:final created),
  ) =>
    _refresh(orders, attempt, created: created),
  (ListShown(:final orders, :final attempt), ListRetryPressed()) => _refresh(
    orders,
    attempt,
  ),
  (
    ListShown(:final orders, :final attempt, canCancelAll: true),
    ListCancelAllPressed(),
  ) =>
    LimitOrdersListNext(ListCancellingAll(orders, attempt + 1), [
      ListCancelAll(attempt + 1),
    ]),
  (
    ListShown(),
    ListLoaded() || ListCancelAllPressed() || ListCancelAllAnswered(),
  ) =>
    LimitOrdersListNext.stay(state),
  (
    ListRefreshing(:final orders, :final attempt, :final pending),
    ListLoaded(attempt: final answered, :final read),
  )
      when answered == attempt =>
    LimitOrdersListNext(switch (read) {
      ReadGot(:final value) => ListShown(
        value.orders,
        attempt,
        problem:
            pending is ListCancelAllNotApplied &&
                (value.orders.isEmpty || value.hasUnresolvedContradiction)
            ? null
            : pending,
        authorization: value,
      ),
      ReadSessionRejected() => ListSignedOut(attempt),
      ReadMissing() => ListShown(
        orders,
        attempt,
        problem: const ListRefreshFailed(ReadProblemMissing()),
      ),
      ReadUnreachable(:final isNetwork) => ListShown(
        orders,
        attempt,
        problem: ListRefreshFailed(
          ReadProblemUnreachable(isNetwork: isNetwork),
        ),
      ),
      ReadMalformed() => ListShown(
        orders,
        attempt,
        problem: const ListRefreshFailed(ReadProblemMalformed()),
      ),
    }),
  // A change seen while reading: the read in flight may predate it.
  (
    ListRefreshing(
      :final orders,
      :final attempt,
      :final pending,
      created: final known,
    ),
    ListRefreshRequested(:final created),
  ) =>
    _refresh(orders, attempt, pending: pending, created: known || created),
  (
    ListRefreshing(),
    ListLoaded() ||
        ListRetryPressed() ||
        ListCancelAllPressed() ||
        ListCancelAllAnswered(),
  ) =>
    LimitOrdersListNext.stay(state),
  (
    ListCancellingAll(:final orders, :final attempt),
    ListCancelAllAnswered(attempt: final answered, :final answer),
  )
      when answered == attempt =>
    switch (answer) {
      CancelAllDone() => _refresh(const [], attempt),
      CancelAllGateRefused(:final refusal) => _refresh(
        orders,
        attempt,
        pending: ListCancelAllRefused(refusal),
      ),
      CancelAllUnsure() => _refresh(
        orders,
        attempt,
        pending: const ListCancelAllNotApplied(),
      ),
      CancelAllSessionRejected() => LimitOrdersListNext(ListSignedOut(attempt)),
    },
  // The list is read again once the cancel-all answers.
  (
    ListCancellingAll(),
    ListLoaded() ||
        ListRefreshRequested() ||
        ListRetryPressed() ||
        ListCancelAllPressed() ||
        ListCancelAllAnswered(),
  ) =>
    LimitOrdersListNext.stay(state),
};
