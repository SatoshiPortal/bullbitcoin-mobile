import 'dart:typed_data';

import 'package:transactions/testing.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' hide Network;
import 'package:sync/sync.dart'
    show
        SignedPsbt,
        SpendOwner,
        SpendReceipt,
        SyncFailure,
        SyncBusyFailure,
        SyncConnectionFailure,
        SyncInvalidTransactionFailure,
        SyncNeedsRepairFailure,
        SyncNotFoundFailure,
        SyncOutcomeUnknownFailure,
        SyncProtectedInputsFailure,
        SyncSpendBlockedFailure;

void main() {
  Future<Result<String, SyncFailure>> unexpectedRaw(
    List<int> bytes, {
    required BitcoinNetwork network,
  }) => fail('Unexpected raw relay');

  test(
    'a busy raw relay admission is a typed refusal without adapter retry',
    () async {
      var attempts = 0;
      final adapter = AppPayjoinBlockchainAdapter(
        (_, _, {required network, built, owner, replacing}) =>
            fail('Unexpected signed spend'),
        broadcastImportedBitcoin: (_, {required network}) async {
          attempts++;
          return const Err(SyncBusyFailure());
        },
      );
      await expectLater(
        adapter.broadcastTransaction(
          network: BitcoinNetwork.testnet,
          transaction: Uint8List(0),
        ),
        throwsA(
          isA<PayjoinSpendBlockedException>().having(
            (refusal) => refusal.busy,
            'busy',
            isTrue,
          ),
        ),
      );
      expect(attempts, 1);
    },
  );

  for (final failure in <SyncFailure>[
    SyncProtectedInputsFailure(),
    const SyncNeedsRepairFailure(),
    const SyncNotFoundFailure(),
  ]) {
    test(
      'raw relay ${failure.logCode} is a typed non-busy spend refusal without retry',
      () async {
        var attempts = 0;
        final adapter = AppPayjoinBlockchainAdapter(
          (_, _, {required network, built, owner, replacing}) =>
              fail('Unexpected signed spend'),
          broadcastImportedBitcoin: (_, {required network}) async {
            attempts++;
            return Err(failure);
          },
        );
        await expectLater(
          adapter.broadcastTransaction(
            network: BitcoinNetwork.testnet,
            transaction: Uint8List(0),
          ),
          throwsA(
            isA<PayjoinSpendBlockedException>().having(
              (refusal) => refusal.busy,
              'busy',
              isFalse,
            ),
          ),
        );
        expect(attempts, 1);
      },
    );
  }

  Future<void> broadcast(Result<SpendReceipt, SyncFailure> outcome) =>
      AppPayjoinBlockchainAdapter(
        (
          walletId,
          transaction, {
          required network,
          built,
          owner,
          replacing,
        }) async {
          expect(walletId, 'wallet-1');
          expect((transaction as SignedPsbt).psbt, 'psbt');
          expect(network, BitcoinNetwork.testnet);
          // The session alone may spend the inputs it reserved.
          expect(owner, SpendOwner(protocol: 'payjoin', session: 'session-1'));
          return outcome;
        },
        broadcastImportedBitcoin: unexpectedRaw,
        busyRetryDelay: Duration.zero,
      ).broadcastPsbt(
        walletId: 'wallet-1',
        sessionId: 'session-1',
        network: BitcoinNetwork.testnet,
        psbt: 'psbt',
      );

  test('an accepted spend completes, durable or not', () async {
    await broadcast(const Ok(SpendReceipt('txid', durable: false)));
  });

  for (final failure in <SyncFailure>[
    const SyncInvalidTransactionFailure(),
    SyncProtectedInputsFailure(),
    const SyncConnectionFailure(),
  ]) {
    test('${failure.logCode} is reported as never attempted', () async {
      await expectLater(
        broadcast(Err(failure)),
        throwsA(isA<PayjoinBroadcastNotAttemptedException>()),
      );
    });
  }

  for (final (failure, busy) in <(SyncFailure, bool)>[
    (const SyncSpendBlockedFailure(), false),
    (const SyncBusyFailure(), true),
  ]) {
    test('a ${failure.logCode} refusal stays a spend refusal', () async {
      await expectLater(
        broadcast(Err(failure)),
        throwsA(
          isA<PayjoinSpendBlockedException>().having(
            (refusal) => refusal.busy,
            'busy',
            busy,
          ),
        ),
      );
    });
  }

  group('a wallet busy with a sync', () {
    Future<void> broadcastThrough(
      List<Result<SpendReceipt, SyncFailure>> outcomes,
    ) {
      var attempt = 0;
      return AppPayjoinBlockchainAdapter(
        (
          walletId,
          transaction, {
          required network,
          built,
          owner,
          replacing,
        }) async {
          expect(owner, SpendOwner(protocol: 'payjoin', session: 'session-1'));
          return outcomes[attempt++];
        },
        broadcastImportedBitcoin: unexpectedRaw,
        busyRetryDelay: Duration.zero,
      ).broadcastPsbt(
        walletId: 'wallet-1',
        sessionId: 'session-1',
        network: BitcoinNetwork.testnet,
        psbt: 'psbt',
      );
    }

    const busy = Err<SpendReceipt, SyncFailure>(SyncBusyFailure());
    const accepted = Ok<SpendReceipt, SyncFailure>(
      SpendReceipt('txid', durable: true),
    );

    test('is asked again until the spend is accepted', () async {
      final outcomes = [busy, busy, accepted];
      await broadcastThrough(outcomes);
    });

    test('pauses only after five busy answers', () async {
      // A sixth attempt would read past the list and fail the test.
      await expectLater(
        broadcastThrough(List.filled(5, busy)),
        throwsA(
          isA<PayjoinSpendBlockedException>().having(
            (refusal) => refusal.busy,
            'busy',
            true,
          ),
        ),
      );
    });

    test('never repeats an attempt whose outcome is unknown', () async {
      await expectLater(
        broadcastThrough([busy, const Err(SyncOutcomeUnknownFailure())]),
        throwsStateError,
      );
    });
  });

  test('an unknown outcome is never reported as not attempted', () async {
    await expectLater(
      broadcast(const Err(SyncOutcomeUnknownFailure())),
      throwsStateError,
    );
  });
}
