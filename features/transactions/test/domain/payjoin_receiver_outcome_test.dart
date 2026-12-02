import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/testing.dart';

PayjoinReceiverSession _receiver({
  required PayjoinStatus status,
  int? amountSat,
  bool hasOriginal = true,
  DateTime? expiresAt,
  DateTime? fallbackAvailableAt,
}) => PayjoinReceiverSession(
  status: status,
  id: '0123456789abcdef',
  network: BitcoinNetwork.testnet,
  walletId: 'w1',
  payjoinUri: 'bitcoin:tb1q?pj=https://payjo.in',
  hasOriginalTransaction: hasOriginal,
  amount: amountSat == null ? null : Sats.fromInt(amountSat),
  createdAt: DateTime.utc(2026),
  expiresAt: expiresAt ?? DateTime.utc(2026, 1, 1, 1),
  fallbackAvailableAt: fallbackAvailableAt,
);

void main() {
  final now = DateTime.utc(2026, 1, 1);

  PayjoinReceiverOutcome outcomeOf(
    PayjoinReceiverSession payjoin, {
    PayjoinStatus? displayStatus,
    int? minimumAmountSat,
  }) => payjoinReceiverOutcome(
    payjoin,
    displayStatus: displayStatus ?? payjoin.status,
    minimumAmountSat: minimumAmountSat,
    now: now,
  );

  group('payjoinReceiverOutcome', () {
    test('explains a decline below the receive minimum', () {
      final outcome = outcomeOf(
        _receiver(status: PayjoinStatus.aborted, amountSat: 5000),
        minimumAmountSat: 10000,
      );
      expect(outcome, PayjoinReceiverOutcome.belowMinimum);
    });

    test('does not claim a below-minimum decline at the threshold', () {
      final outcome = outcomeOf(
        _receiver(status: PayjoinStatus.aborted, amountSat: 10000),
        minimumAmountSat: 10000,
      );
      expect(outcome, PayjoinReceiverOutcome.receivedWithoutPayjoin);
    });

    test('stays generic when the minimum is unknown: it cannot prove one', () {
      final outcome = outcomeOf(
        _receiver(status: PayjoinStatus.aborted, amountSat: 5000),
      );
      expect(outcome, PayjoinReceiverOutcome.receivedWithoutPayjoin);
    });

    test('stays generic when the declined session has no amount', () {
      final outcome = outcomeOf(
        _receiver(status: PayjoinStatus.aborted),
        minimumAmountSat: 10000,
      );
      expect(outcome, PayjoinReceiverOutcome.receivedWithoutPayjoin);
    });

    test('an expired session with an original explains the closed window', () {
      final outcome = outcomeOf(
        _receiver(status: PayjoinStatus.expired, amountSat: 50000),
      );
      expect(outcome, PayjoinReceiverOutcome.expired);
    });

    test('an expired session without a payment says none arrived', () {
      final outcome = outcomeOf(
        _receiver(status: PayjoinStatus.expired, hasOriginal: false),
      );
      expect(outcome, PayjoinReceiverOutcome.expiredWithoutPayment);
    });

    for (final status in [
      PayjoinStatus.started,
      PayjoinStatus.requested,
      PayjoinStatus.proposed,
    ]) {
      test('a $status session has nothing terminal to explain', () {
        expect(
          outcomeOf(_receiver(status: status, amountSat: 50000)),
          PayjoinReceiverOutcome.none,
        );
      });
    }

    test('a completed session has nothing to explain', () {
      expect(
        outcomeOf(_receiver(status: PayjoinStatus.completed, amountSat: 5000)),
        PayjoinReceiverOutcome.none,
      );
    });

    test('the displayed status wins over the persisted one', () {
      // The wallet already holds the original while the session has not caught
      // up: the details show it as aborted, so the explanation must follow.
      final outcome = outcomeOf(
        _receiver(status: PayjoinStatus.requested, amountSat: 5000),
        displayStatus: PayjoinStatus.aborted,
        minimumAmountSat: 10000,
      );
      expect(outcome, PayjoinReceiverOutcome.belowMinimum);
    });
  });

  group('payjoinReceiverCountdownVisible', () {
    test('counts down an ongoing fallback that ends within the hour', () {
      expect(
        payjoinReceiverCountdownVisible(
          _receiver(
            status: PayjoinStatus.requested,
            expiresAt: now.add(const Duration(minutes: 30)),
          ),
          now: now,
        ),
        isTrue,
      );
    });

    test('has no countdown while the fallback is further away', () {
      expect(
        payjoinReceiverCountdownVisible(
          _receiver(
            status: PayjoinStatus.requested,
            expiresAt: now.add(const Duration(hours: 3)),
          ),
          now: now,
        ),
        isFalse,
      );
    });

    test('has no countdown without an original to fall back to', () {
      expect(
        payjoinReceiverCountdownVisible(
          _receiver(
            status: PayjoinStatus.requested,
            hasOriginal: false,
            expiresAt: now.add(const Duration(minutes: 30)),
          ),
          now: now,
        ),
        isFalse,
      );
    });

    test('has no countdown until a published fallback becomes available', () {
      expect(
        payjoinReceiverCountdownVisible(
          _receiver(
            status: PayjoinStatus.requested,
            expiresAt: now.add(const Duration(minutes: 30)),
            fallbackAvailableAt: now.add(const Duration(minutes: 10)),
          ),
          now: now,
        ),
        isFalse,
      );
    });

    test('has no countdown once the session is resolved', () {
      expect(
        payjoinReceiverCountdownVisible(
          _receiver(
            status: PayjoinStatus.aborted,
            expiresAt: now.add(const Duration(minutes: 30)),
          ),
          now: now,
        ),
        isFalse,
      );
    });
  });
}
