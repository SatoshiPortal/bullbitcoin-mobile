import 'package:bull_exchange/src/limit_orders/presentation/limit_order_cancel.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_details_flow.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart'
    show ReadProblemMissing, ReadProblemUnreachable;
import 'package:flutter_test/flutter_test.dart';

import '../limit_order_fixtures.dart';

final _active = limitOrder();
final _cancelled = limitOrder(status: LimitOrderStatus.cancelled);

LimitDetailsState _apply(
  LimitDetailsState state,
  List<LimitDetailsEvent> events,
) {
  var next = state;
  for (final event in events) {
    next = transitionLimitDetails(next, event).state;
  }
  return next;
}

final _loading = limitDetailsStart(limitSession, _active.id).state;
final _failed = _apply(_loading, const [
  DetailsLoaded(1, ReadUnreachable('down', isNetwork: true)),
]);
final _shown = _apply(_loading, [DetailsLoaded(1, ReadGot(_active))]);
final _cancelling = _apply(_shown, const [
  DetailsCancelChanged(CancelPressed()),
]);
final _cancelledShown = _apply(_cancelling, [
  DetailsCancelChanged(CancelAnswered(1, CancelAnsweredOrder(_cancelled))),
]);
const _ended = DetailsSessionEnded(changed: false);
const _closed = DetailsClosed(changed: false);

final _states = <String, LimitDetailsState>{
  'loading': _loading,
  'failed': _failed,
  'shown': _shown,
  'cancelling': _cancelling,
  'ended': _ended,
  'closed': _closed,
};

final _events = <String, LimitDetailsEvent>{
  'loaded': DetailsLoaded(1, ReadGot(_active)),
  'retry': const DetailsRetryPressed(),
  'cancel': const DetailsCancelChanged(CancelPressed()),
  'back': const DetailsBackPressed(),
  'session': const DetailsSessionChanged(limitOtherSession),
};

const _moves = <(String, String), Type>{
  ('loading', 'loaded'): DetailsShown,
  ('loading', 'back'): DetailsClosed,
  ('loading', 'session'): DetailsSessionEnded,
  ('failed', 'retry'): DetailsLoading,
  ('failed', 'back'): DetailsClosed,
  ('failed', 'session'): DetailsSessionEnded,
  ('shown', 'cancel'): DetailsShown,
  ('shown', 'back'): DetailsClosed,
  ('shown', 'session'): DetailsSessionEnded,
  ('cancelling', 'session'): DetailsSessionEnded,
  ('ended', 'back'): DetailsClosed,
};

void main() {
  test('the sample states are the ones they name', () {
    expect(_failed, isA<DetailsFailed>());
    expect(_shown, isA<DetailsShown>());
    expect(
      _cancelling,
      isA<DetailsShown>().having(
        (s) => s.cancel,
        'cancel',
        isA<CancelSending>(),
      ),
    );
  });

  group('every (state, event) pair', () {
    for (final MapEntry(key: stateName, value: state) in _states.entries) {
      for (final MapEntry(key: eventName, value: event) in _events.entries) {
        final expected = _moves[(stateName, eventName)];
        test('$stateName + $eventName', () {
          final next = transitionLimitDetails(state, event);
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
    final reached = <Type>{limitDetailsStart(null, 'x').state.runtimeType};
    for (final state in _states.values) {
      reached.add(state.runtimeType);
      for (final event in _events.values) {
        reached.add(transitionLimitDetails(state, event).state.runtimeType);
      }
    }
    expect(reached, {
      DetailsLoading,
      DetailsFailed,
      DetailsShown,
      DetailsSessionEnded,
      DetailsClosed,
    });
  });

  test('the first read and a Retry read the order with their attempt', () {
    expect(limitDetailsStart(limitSession, 'lo-1').effects, [
      const DetailsRead('lo-1', 1),
    ]);
    expect(
      transitionLimitDetails(_failed, const DetailsRetryPressed()).effects,
      [const DetailsRead('lo-1', 2)],
    );
  });

  test('Back while the cancel runs is a stay', () {
    expect(
      identical(
        transitionLimitDetails(_cancelling, const DetailsBackPressed()).state,
        _cancelling,
      ),
      isTrue,
    );
  });

  test('leaving after a cancel says the order changed', () {
    expect(
      transitionLimitDetails(_cancelledShown, const DetailsBackPressed()).state,
      const DetailsClosed(changed: true),
    );
    expect(
      transitionLimitDetails(_shown, const DetailsBackPressed()).state,
      const DetailsClosed(changed: false),
    );
  });

  test('a session ended during the cancel reloads the list on leaving', () {
    final ended = transitionLimitDetails(
      _cancelling,
      const DetailsCancelChanged(
        CancelAnswered(1, CancelAnsweredSessionRejected()),
      ),
    ).state;
    expect(ended, const DetailsSessionEnded(changed: true));
    expect(
      transitionLimitDetails(ended, const DetailsBackPressed()).state,
      const DetailsClosed(changed: true),
    );
  });

  group('an order the opener already holds', () {
    final executed = limitOrder(status: LimitOrderStatus.executed);

    test(
      'cannot cancel a cached row until the authoritative read succeeds',
      () {
        const cancel = DetailsCancelChanged(CancelPressed());
        final start = limitDetailsStart(
          limitSession,
          _active.id,
          known: _active,
        );
        final pendingCancel = transitionLimitDetails(start.state, cancel);
        expect(pendingCancel.effects, isEmpty);
        expect(pendingCancel.state, same(start.state));

        final failed = transitionLimitDetails(
          start.state,
          const DetailsLoaded(1, ReadUnreachable('down', isNetwork: true)),
        );
        final failedCancel = transitionLimitDetails(failed.state, cancel);
        expect(failedCancel.effects, isEmpty);
        expect(failedCancel.state, same(failed.state));

        final retry = transitionLimitDetails(
          failed.state,
          const DetailsRetryPressed(),
        );
        expect(retry.effects, [DetailsRead(_active.id, 2)]);
        expect(
          transitionLimitDetails(
            retry.state,
            DetailsLoaded(1, ReadGot(_active)),
          ).state,
          same(retry.state),
        );
        final refreshed = transitionLimitDetails(
          retry.state,
          DetailsLoaded(2, ReadGot(limitOrder())),
        );
        expect(transitionLimitDetails(refreshed.state, cancel).effects, [
          DetailsCancelEffect(CancelSend(_active.id, 1)),
        ]);
      },
    );

    test('is shown at once while a read refreshes it', () {
      final start = limitDetailsStart(limitSession, _active.id, known: _active);
      expect(
        start.state,
        DetailsShown(limitSession, CancelAwaitingRead(_active, 1)),
      );
      expect(start.effects, [DetailsRead(_active.id, 1)]);
    });

    test('for another order is ignored and the details load', () {
      final start = limitDetailsStart(limitSession, 'other', known: _active);
      expect(start.state, isA<DetailsLoading>());
    });

    test('is replaced by the refreshed order', () {
      final shown = limitDetailsStart(
        limitSession,
        _active.id,
        known: _active,
      ).state;
      final next = transitionLimitDetails(
        shown,
        DetailsLoaded(1, ReadGot(executed)),
      );
      // Its status is no longer the list's: the list reads again on Back.
      expect(
        next.state,
        DetailsShown(limitSession, CancelIdle(executed), stale: true),
      );
      expect(next.effects, isEmpty);
    });

    test('stays shown when the refresh fails', () {
      final shown = limitDetailsStart(
        limitSession,
        _active.id,
        known: _active,
      ).state;
      final next = transitionLimitDetails(
        shown,
        const DetailsLoaded(1, ReadUnreachable('down', isNetwork: true)),
      );
      expect(
        next.state,
        isA<DetailsShown>()
            .having((s) => s.order, 'order', same(_active))
            .having(
              (s) => s.cancel,
              'cancel',
              isA<CancelAwaitingRead>().having(
                (s) => s.problem,
                'problem',
                isA<ReadProblemUnreachable>(),
              ),
            ),
      );
    });

    test('that is gone says so, and Retry reads again', () {
      final shown = limitDetailsStart(
        limitSession,
        _active.id,
        known: _active,
      ).state;
      final missing = transitionLimitDetails(
        shown,
        const DetailsLoaded(1, ReadMissing()),
      ).state;
      expect(
        missing,
        DetailsFailed(
          limitSession,
          _active.id,
          1,
          const ReadProblemMissing(),
          stale: true,
        ),
      );
      final retry = transitionLimitDetails(
        missing,
        const DetailsRetryPressed(),
      );
      expect(retry.state, isA<DetailsLoading>());
      expect(retry.effects, [DetailsRead(_active.id, 2)]);
    });

    test('ends with the session its refresh was refused for', () {
      final shown = limitDetailsStart(
        limitSession,
        _active.id,
        known: _active,
      ).state;
      expect(
        transitionLimitDetails(
          shown,
          const DetailsLoaded(
            1,
            ReadSessionRejected(ExchangeSessionRejection.server),
          ),
        ).state,
        const DetailsSessionEnded(changed: false),
      );
    });

    test('makes the opener read again when the refresh contradicts it', () {
      LimitDetailsState shownWith(ExchangeRead<LimitOrder> read) =>
          transitionLimitDetails(
            limitDetailsStart(limitSession, _active.id, known: _active).state,
            DetailsLoaded(1, read),
          ).state;
      LimitDetailsState back(LimitDetailsState state) =>
          transitionLimitDetails(state, const DetailsBackPressed()).state;

      // The same row: the list was right.
      expect(
        back(shownWith(ReadGot(limitOrder()))),
        const DetailsClosed(changed: false),
      );
      // Another price under the same status, another status, or gone: the
      // list's row is out of date.
      expect(
        back(shownWith(ReadGot(limitOrder(limitPrice: 91000)))),
        const DetailsClosed(changed: true),
      );
      expect(
        back(shownWith(ReadGot(executed))),
        const DetailsClosed(changed: true),
      );
      final missing = shownWith(const ReadMissing());
      expect(back(missing), const DetailsClosed(changed: true));
      // Retry keeps knowing it, whatever the read then says.
      final retried = _apply(missing, const [
        DetailsRetryPressed(),
        DetailsLoaded(2, ReadUnreachable('down', isNetwork: true)),
      ]);
      expect(back(retried), const DetailsClosed(changed: true));
    });

    test('keeps a missing or refused read out of a running cancel', () {
      for (final read in const <ExchangeRead<LimitOrder>>[
        ReadMissing(),
        ReadSessionRejected(ExchangeSessionRejection.server),
      ]) {
        final next = transitionLimitDetails(
          _cancelling,
          DetailsLoaded(1, read),
        );
        expect(identical(next.state, _cancelling), isTrue);
      }
    });

    test('is not replaced once a cancel started', () {
      final next = transitionLimitDetails(
        _cancelling,
        DetailsLoaded(1, ReadGot(executed)),
      );
      expect(identical(next.state, _cancelling), isTrue);
    });
  });
}
