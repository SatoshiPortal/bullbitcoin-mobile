import 'package:bull_exchange/src/limit_orders/presentation/limit_orders_list.dart';
import 'package:exchange/exchange.dart';
import 'package:flutter_test/flutter_test.dart';

import '../limit_order_fixtures.dart';

List<LimitOrder> _orders(int count) =>
    List.generate(count, (i) => limitOrder(id: 'lo-$i'));

final _two = _orders(2);

LimitOrdersListState _apply(
  LimitOrdersListState state,
  List<LimitOrdersListEvent> events,
) {
  var next = state;
  for (final event in events) {
    next = transitionLimitOrdersList(next, event).state;
  }
  return next;
}

const _loading = ListLoading(1);
final _failed = _apply(_loading, const [
  ListLoaded(1, ReadUnreachable('down', isNetwork: true)),
]);
final _signedOut = _apply(_loading, const [
  ListLoaded(1, ReadSessionRejected(ExchangeSessionRejection.server)),
]);
final _shown = _apply(_loading, [ListLoaded(1, ReadGot(limitSnapshot(_two)))]);
final _refreshing = _apply(_shown, const [ListRefreshRequested()]);
final _cancelling = _apply(_shown, const [ListCancelAllPressed()]);

final _states = <String, LimitOrdersListState>{
  'loading': _loading,
  'failed': _failed,
  'signedOut': _signedOut,
  'shown': _shown,
  'refreshing': _refreshing,
  'cancelling': _cancelling,
};

/// Answers of attempt 1: only the first load's are current.
final _events = <String, LimitOrdersListEvent>{
  'loaded': ListLoaded(1, ReadGot(limitSnapshot(_two))),
  'refresh': const ListRefreshRequested(),
  'retry': const ListRetryPressed(),
  'cancelAll': const ListCancelAllPressed(),
  'cancelAnswered': const ListCancelAllAnswered(1, CancelAllDone()),
};

const _moves = <(String, String), Type>{
  ('loading', 'loaded'): ListShown,
  ('failed', 'refresh'): ListLoading,
  ('failed', 'retry'): ListLoading,
  ('signedOut', 'refresh'): ListLoading,
  ('signedOut', 'retry'): ListLoading,
  ('shown', 'refresh'): ListRefreshing,
  ('shown', 'retry'): ListRefreshing,
  ('shown', 'cancelAll'): ListCancellingAll,
  ('refreshing', 'refresh'): ListRefreshing,
};

void main() {
  test('the sample states are the ones they name', () {
    expect(_failed, isA<ListFailed>());
    expect(_signedOut, isA<ListSignedOut>());
    expect(_shown, isA<ListShown>());
    expect(_refreshing, isA<ListRefreshing>());
    expect(_cancelling, isA<ListCancellingAll>());
  });

  group('every (state, event) pair', () {
    for (final MapEntry(key: stateName, value: state) in _states.entries) {
      for (final MapEntry(key: eventName, value: event) in _events.entries) {
        final expected = _moves[(stateName, eventName)];
        test('$stateName + $eventName', () {
          final next = transitionLimitOrdersList(state, event);
          if (expected == null) {
            expect(identical(next.state, state), isTrue, reason: '$next');
            expect(next.effects, isEmpty);
          } else {
            expect(next.state.runtimeType, expected);
          }
        });
      }
    }
  });

  test('every state is reachable', () {
    final reached = <Type>{limitOrdersListStart.state.runtimeType};
    for (final state in _states.values) {
      reached.add(state.runtimeType);
      for (final event in _events.values) {
        reached.add(transitionLimitOrdersList(state, event).state.runtimeType);
      }
    }
    expect(reached, {
      ListLoading,
      ListFailed,
      ListSignedOut,
      ListShown,
      ListRefreshing,
      ListCancellingAll,
    });
  });

  test('a list read that started before a cancel-all is a stay (LIM-7)', () {
    final refreshing = _refreshing as ListRefreshing;
    final cancelling = transitionLimitOrdersList(
      ListShown(
        refreshing.orders,
        refreshing.attempt,
        authorization: limitSnapshot(refreshing.orders),
      ),
      const ListCancelAllPressed(),
    ).state;
    expect(
      identical(
        transitionLimitOrdersList(
          cancelling,
          ListLoaded(refreshing.attempt, ReadGot(limitSnapshot(_two))),
        ).state,
        cancelling,
      ),
      isTrue,
    );
  });

  test('a cancel-all reads the list again after any answer', () {
    final cancelling = _cancelling as ListCancellingAll;
    for (final answer in const [CancelAllDone(), CancelAllUnsure()]) {
      final next = transitionLimitOrdersList(
        cancelling,
        ListCancelAllAnswered(cancelling.attempt, answer),
      );
      expect(next.state, isA<ListRefreshing>());
      expect(next.effects, [ListFetch(cancelling.attempt + 1)]);
    }
  });

  test('orders left after an unsure cancel-all are said so', () {
    final cancelling = _cancelling as ListCancellingAll;
    final refreshing = transitionLimitOrdersList(
      cancelling,
      ListCancelAllAnswered(cancelling.attempt, const CancelAllUnsure()),
    ).state;
    final shown = transitionLimitOrdersList(
      refreshing,
      ListLoaded(refreshing.attempt, ReadGot(limitSnapshot(_two))),
    ).state;
    expect(
      shown,
      isA<ListShown>().having(
        (s) => s.problem,
        'problem',
        isA<ListCancelAllNotApplied>(),
      ),
    );
  });

  test(
    'passive rows and a contradictory verification cannot authorize writes',
    () {
      final preview = transitionLimitOrdersList(
        _loading,
        ListCacheLoaded(1, _two),
      );
      expect(preview.state, isA<ListRefreshing>());
      expect(preview.effects, const [ListFetch(1)]);
      expect(
        transitionLimitOrdersList(
          preview.state,
          const ListCancelAllPressed(),
        ).effects,
        isEmpty,
      );

      final cancelling = _cancelling as ListCancellingAll;
      final verifying = transitionLimitOrdersList(
        cancelling,
        ListCancelAllAnswered(cancelling.attempt, const CancelAllUnsure()),
      ).state;
      final blocked = transitionLimitOrdersList(
        verifying,
        ListLoaded(
          verifying.attempt,
          ReadGot(limitSnapshot(_two, contradiction: true)),
        ),
      ).state;
      expect(
        blocked,
        isA<ListShown>()
            .having((s) => s.canCreate, 'canCreate', isFalse)
            .having((s) => s.canCancelAll, 'canCancelAll', isFalse)
            .having(
              (s) => s.authorizationUnavailable,
              'authorizationUnavailable',
              isTrue,
            ),
      );
      expect(
        transitionLimitOrdersList(
          blocked,
          const ListCancelAllPressed(),
        ).effects,
        isEmpty,
      );
      expect(
        transitionLimitOrdersList(blocked, const ListRetryPressed()).effects,
        [ListFetch(blocked.attempt + 1)],
      );
    },
  );

  test('a refused cancel-all keeps the orders and says why', () {
    final cancelling = _cancelling as ListCancellingAll;
    expect(
      transitionLimitOrdersList(
        cancelling,
        ListCancelAllAnswered(
          cancelling.attempt,
          const CancelAllGateRefused(
            WriteGateBusy(FinancialWriteKind.limitOrderCancel),
          ),
        ),
      ).state,
      isA<ListRefreshing>().having(
        (s) => s.pending,
        'pending',
        isA<ListCancelAllRefused>(),
      ),
    );
  });

  test('a failed refresh keeps the orders shown', () {
    final refreshing = _refreshing as ListRefreshing;
    expect(
      transitionLimitOrdersList(
        refreshing,
        ListLoaded(
          refreshing.attempt,
          const ReadUnreachable('down', isNetwork: true),
        ),
      ).state,
      isA<ListShown>()
          .having((s) => s.orders, 'orders', same(_two))
          .having((s) => s.problem, 'problem', isA<ListRefreshFailed>())
          .having((s) => s.canCreate, 'canCreate', isFalse)
          .having((s) => s.canCancelAll, 'canCancelAll', isFalse),
    );
  });

  test('the maximum of active orders stops creating', () {
    final four = _orders(4);
    expect(
      ListShown(four, 1, authorization: limitSnapshot(four)).canCreate,
      isTrue,
    );
    expect(
      ListShown(
        four,
        1,
        authorization: limitSnapshot(four, effectiveOpenCount: 5),
      ).canCreate,
      isFalse,
    );
    expect(ListShown(four, 1).canCreate, isFalse);
  });

  test('only the read after a new order knows the list misses it', () {
    final shownEmpty = _apply(_loading, [
      ListLoaded(1, ReadGot(limitSnapshot([]))),
    ]);
    // A notification (one arrives for each cancelled order) or any other
    // read leaves the empty list as the best known.
    expect(
      _apply(shownEmpty, const [ListRefreshRequested()]),
      isA<ListRefreshing>().having((s) => s.created, 'created', isFalse),
    );
    expect(
      _apply(_cancelling, [
        ListCancelAllAnswered(_cancelling.attempt, const CancelAllDone()),
      ]),
      isA<ListRefreshing>().having((s) => s.created, 'created', isFalse),
    );
    // After a new order it is known to miss it, also when a notification
    // arrives during that read.
    expect(
      _apply(shownEmpty, const [
        ListRefreshRequested(created: true),
        ListRefreshRequested(),
      ]),
      isA<ListRefreshing>().having((s) => s.created, 'created', isTrue),
    );
  });

  test('an empty list whose read failed loads when read again', () {
    final failedEmpty = _apply(_loading, [
      ListLoaded(1, ReadGot(limitSnapshot([]))),
      const ListRefreshRequested(created: true),
      const ListLoaded(2, ReadUnreachable('down', isNetwork: true)),
    ]);
    expect(
      failedEmpty,
      isA<ListShown>()
          .having((s) => s.orders, 'orders', isEmpty)
          .having((s) => s.problem, 'problem', isA<ListRefreshFailed>()),
    );
    // Retry, or a notification: it is not known to be empty, so it loads.
    for (final event in const <LimitOrdersListEvent>[
      ListRetryPressed(),
      ListRefreshRequested(),
    ]) {
      final next = transitionLimitOrdersList(failedEmpty, event);
      expect(next.state, const ListLoading(3));
      expect(next.effects, const [ListFetch(3)]);
    }
  });
}
