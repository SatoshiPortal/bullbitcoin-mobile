import 'dart:async';
import 'dart:typed_data';

import 'package:bull_exchange/src/payin/spend_options.dart';
import 'package:bull_exchange/src/payin/spend_options_runner.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fees/fees.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sync/sync.dart' show BitcoinCoin, Coin, Keychain;

const _fees = FeeOptions(
  fastest: RelativeFee(2500),
  economic: RelativeFee(1250),
  slow: RelativeFee(500),
  minRelay: RelativeFee(25),
);
const _shape = SpendPreviewShape(
  'w1',
  SpendPreviewTarget('bc1q', 1000),
  true,
  {},
);
const _slot = BitcoinFeePreviewSlot(feeSat: 300, txSize: 140);

void main() {
  test(
    'refreshing candidates restores automatic previews at the same target',
    () {
      fakeAsync((async) {
        SpendOptionsState state = const SpendOptionsReady(
          walletId: 'w1',
          fees: _fees,
        );
        final candidates = Completer<List<Coin>?>();
        final refreshed = Completer<Map<FeeSelection, BitcoinFeePreviewSlot>>();
        final builds = <SpendPreviewShape>[];
        late final SpendOptionsRunner runner;
        void dispatch(SpendOptionsEvent event) {
          final next = transitionSpendOptions(state, event);
          state = next.state;
          runner.run(next.effects);
        }

        runner = SpendOptionsRunner((
          fees: () async => _fees,
          coins: (_) => candidates.future,
          presets: (shape, _) {
            builds.add(shape);
            return builds.length == 1
                ? Future.value({FeeSelection.fastest: _slot})
                : refreshed.future;
          },
          custom: (_, _) => fail('No custom fee was selected'),
        ), dispatch);
        addTearDown(runner.close);

        dispatch(SpendTargetSet(_shape.target));
        async.flushMicrotasks();
        final before = state as SpendOptionsReady;
        expect(before.selected, isEmpty);
        expect(before.previews.fastest, _slot);
        expect(builds, [_shape]);

        dispatch(const SpendCoinsRequested());
        final loading = state as SpendOptionsReady;
        expect(loading.previews, BitcoinFeePreviewCache.empty);
        expect(loading.epoch, greaterThan(before.epoch));
        expect(spendOptionsChosen(loading), isA<SpendNotChosen>());
        expect(builds, [_shape]);

        candidates.complete([
          BitcoinCoin(
            outpoint: (txId: 'coin', vout: 0),
            amountSat: BigInt.from(5000),
            scriptPubkey: Uint8List(0),
            address: 'bc1qcoin',
            keychain: Keychain.external,
            confirmations: 1,
          ),
        ]);
        async.flushMicrotasks();
        expect(builds, [_shape, _shape]);
        expect((state as SpendOptionsReady).previews.presetsLoading, isTrue);

        // Closing without a pick sends no selection or target event.
        const newSlot = BitcoinFeePreviewSlot(feeSat: 330, txSize: 142);
        refreshed.complete({FeeSelection.fastest: newSlot});
        async.flushMicrotasks();
        final ready = state as SpendOptionsReady;
        expect(ready.target, before.target);
        expect(ready.selected, isEmpty);
        expect(ready.previews.fastest, newSlot);
        expect(ready.previews.presetsLoading, isFalse);
        expect(
          (spendOptionsChosen(ready) as SpendChosen).options?.coins,
          isEmpty,
        );
      });
    },
  );

  test('every answer carries the attempt or epoch of its effect', () {
    fakeAsync((async) {
      final events = <SpendOptionsEvent>[];
      var feesOk = false;
      final runner = SpendOptionsRunner((
        fees: () async => feesOk ? _fees : null,
        coins: (walletId) async => null,
        presets: (shape, fees) async => {FeeSelection.fastest: _slot},
        custom: (shape, fee) async => _slot,
      ), events.add);
      runner.run(const [
        SpendLoadFees(1),
        SpendLoadCoins('w1'),
        SpendPreviewPresets(3, _fees, _shape),
        SpendPreviewCustom(3, RelativeFee(800), _shape),
      ]);
      async.flushMicrotasks();
      feesOk = true;
      runner.run(const [SpendLoadFees(2)]);
      async.flushMicrotasks();
      expect(
        events[0],
        isA<SpendFeesFailed>().having((e) => e.attempt, 'attempt', 1),
      );
      expect(
        events[1],
        isA<SpendCoinsRead>().having((e) => e.coins, 'coins', isNull),
      );
      expect(
        events[2],
        isA<SpendPresetsPreviewed>().having((e) => e.epoch, 'epoch', 3),
      );
      expect(
        events[3],
        isA<SpendCustomPreviewed>()
            .having((e) => e.epoch, 'epoch', 3)
            .having((e) => e.fee, 'fee', const RelativeFee(800)),
      );
      expect(
        events[4],
        isA<SpendFeesLoaded>().having((e) => e.attempt, 'attempt', 2),
      );
    });
  });

  test('nothing is answered after close', () {
    fakeAsync((async) {
      final events = <SpendOptionsEvent>[];
      final runner = SpendOptionsRunner((
        fees: () async => _fees,
        coins: (walletId) async => const [],
        presets: (shape, fees) async => const {},
        custom: (shape, fee) async => _slot,
      ), events.add);
      runner.run(const [SpendLoadFees(1)]);
      runner.close();
      async.flushMicrotasks();
      expect(events, isEmpty);
    });
  });
}
