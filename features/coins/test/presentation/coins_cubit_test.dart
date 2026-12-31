import 'package:coins/src/domain/usecases/watch_wallet_revisions_usecase.dart';

import 'dart:async';

import 'package:primitives/primitives.dart';
import 'package:coins/src/domain/coins_failure.dart';
import 'package:coins/src/domain/usecases/add_coin_label_usecase.dart';
import 'package:coins/src/domain/usecases/freeze_utxos_usecase.dart';
import 'package:coins/src/domain/usecases/remove_coin_label_usecase.dart';
import 'package:coins/src/domain/usecases/get_utxos_usecase.dart';
import 'package:coins/src/domain/usecases/refresh_coins_usecase.dart';
import 'package:coins/src/domain/usecases/unfreeze_utxos_usecase.dart';
import 'package:coins/src/domain/utxo_sort_filter.dart';
import 'package:coins/src/domain/wallet_utxo.dart';
import 'package:coins/src/presentation/coins_cubit.dart';
import 'package:coins/src/presentation/coins_state.dart';
import 'package:labels/labels.dart';
import 'package:sync/sync.dart' show WalletKey, WalletRevision;
import 'package:sync/testing.dart' show testRevision;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:coins/testing.dart';

import 'package:coins/src/domain/usecases/load_coin_label_filters_usecase.dart';

class _MockGetUtxosUsecase extends Mock implements GetUtxosUsecase {}

class _MockFreezeUtxosUsecase extends Mock implements FreezeUtxosUsecase {}

class _MockUnfreezeUtxosUsecase extends Mock implements UnfreezeUtxosUsecase {}

class _MockRefreshCoinsUsecase extends Mock implements RefreshCoinsUsecase {}

class _MockLabels extends Mock implements Labels {}

class _MockAddCoinLabelUsecase extends Mock implements AddCoinLabelUsecase {}

class _MockRemoveCoinLabelUsecase extends Mock
    implements RemoveCoinLabelUsecase {}

void main() {
  late _MockGetUtxosUsecase getUtxos;
  late _MockFreezeUtxosUsecase freezeUtxos;
  late _MockUnfreezeUtxosUsecase unfreezeUtxos;
  late _MockRefreshCoinsUsecase refreshCoins;
  late _MockLabels labelsFacade;
  late _MockAddCoinLabelUsecase addLabel;
  late _MockRemoveCoinLabelUsecase removeLabel;
  late StreamController<WalletRevision> revisions;
  late StreamController<String> startedController;
  late StreamController<String> finishedController;

  const walletId = 'w1';

  CoinsCubit buildCubit() => CoinsCubit(
    watchWalletRevisionsUsecase: WatchWalletRevisionsUsecase(
      (id) => revisions.stream
          .map((r) => r.key.id)
          .where((value) => id == null || value == id),
    ),
    walletId: walletId,
    getUtxosUsecase: getUtxos,
    freezeUtxosUsecase: freezeUtxos,
    unfreezeUtxosUsecase: unfreezeUtxos,
    refreshCoinsUsecase: refreshCoins,
    loadCoinLabelFilters: LoadCoinLabelFiltersUsecase(labelsFacade),
    addCoinLabelUsecase: addLabel,
    removeCoinLabelUsecase: removeLabel,
    startedSyncs: startedController.stream,
    finishedSyncs: finishedController.stream,
  );

  setUp(() {
    revisions = StreamController<WalletRevision>.broadcast();
    getUtxos = _MockGetUtxosUsecase();
    freezeUtxos = _MockFreezeUtxosUsecase();
    unfreezeUtxos = _MockUnfreezeUtxosUsecase();
    refreshCoins = _MockRefreshCoinsUsecase();
    labelsFacade = _MockLabels();
    addLabel = _MockAddCoinLabelUsecase();
    removeLabel = _MockRemoveCoinLabelUsecase();
    startedController = StreamController<String>.broadcast();
    finishedController = StreamController<String>.broadcast();

    when(() => labelsFacade.suggestions())
        .thenAnswer((_) async => Ok(<String>{}));
    when(() => refreshCoins.execute(walletId: any(named: 'walletId')))
        .thenAnswer((_) async {});
  });

  tearDown(() {
    revisions.close();
    startedController.close();
    finishedController.close();
  });

  test('wallet revisions coalesce local reloads without sync events', () {
    fakeAsync((async) {
      when(() => getUtxos.execute(walletId: walletId))
          .thenAnswer((_) async => const Ok([]));
      final cubit = buildCubit();
      WalletRevision revision(String id, int number) => testRevision(
        key: WalletKey(id: id, network: BitcoinNetwork.testnet),
        generation: 1,
        revision: number,
      );
      revisions.add(revision('other', 1));
      async.elapse(const Duration(seconds: 3));
      verifyNever(() => getUtxos.execute(walletId: walletId));
      revisions.add(revision(walletId, 1));
      revisions.add(revision(walletId, 2));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 3));
      async.flushMicrotasks();
      verify(() => getUtxos.execute(walletId: walletId)).called(1);
      expect(cubit.state.syncing, isFalse);
      cubit.close();
      async.flushMicrotasks();
      revisions.add(revision(walletId, 3));
      async.elapse(const Duration(seconds: 3));
      verifyNever(() => getUtxos.execute(walletId: walletId));
    });
  });

  group('load', () {
    test('emits ready with utxos when load succeeds', () async {
      final utxos = [
        walletUtxoFixture(sats: 100),
        walletUtxoFixture(sats: 200),
      ];
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok(utxos));

      final cubit = buildCubit();
      await cubit.load();

      expect(cubit.state.status, CoinsStatus.ready);
      expect(cubit.state.utxos, hasLength(2));
      await cubit.close();
    });

    test('emits empty when no utxos', () async {
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => const Ok([]));

      final cubit = buildCubit();
      await cubit.load();

      expect(cubit.state.status, CoinsStatus.empty);
      await cubit.close();
    });

    test('emits error holding a CoinsFailure on failure', () async {
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => const Err(CoinsLoadFailure()));

      final cubit = buildCubit();
      await cubit.load();

      expect(cubit.state.status, CoinsStatus.error);
      expect(cubit.state.failure, isA<CoinsLoadFailure>());
      await cubit.close();
    });
  });

  group('a wallet busy with an update', () {
    test('keeps the list, shows no failure and reads again', () {
      fakeAsync((async) {
        final coins = [walletUtxoFixture(sats: 100)];
        final answers = <Result<List<WalletUtxo>, CoinsFailure>>[
          Ok(coins),
          const Err(CoinsBusyFailure()),
          Ok(coins),
        ];
        var loadCalls = 0;
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => answers[loadCalls++]);
        final failures = <CoinsFailure?>[];
        final cubit = buildCubit();
        final sub = cubit.stream.listen((s) => failures.add(s.failure));

        cubit.load();
        async.flushMicrotasks();
        cubit.load();
        async.flushMicrotasks();

        expect(cubit.state.status, CoinsStatus.ready);
        expect(cubit.state.utxos, coins);
        expect(loadCalls, 2);

        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();

        expect(loadCalls, 3);
        expect(cubit.state.status, CoinsStatus.ready);
        expect(failures.whereType<CoinsFailure>(), isEmpty);
        sub.cancel();
        cubit.close();
        async.flushMicrotasks();
      });
    });

    test('reports a load failure when the wallet stays busy', () {
      fakeAsync((async) {
        var loadCalls = 0;
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) async {
              loadCalls++;
              return const Err(CoinsBusyFailure());
            });
        final cubit = buildCubit();

        cubit.load();
        for (var i = 0; i < 5; i++) {
          async.flushMicrotasks();
          expect(cubit.state.failure, isNull);
          async.elapse(const Duration(seconds: 3));
        }
        async.flushMicrotasks();

        expect(loadCalls, 6);
        expect(cubit.state.status, CoinsStatus.error);
        expect(cubit.state.failure, isA<CoinsBusyFailure>());
        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();
        expect(loadCalls, 6);
        cubit.close();
        async.flushMicrotasks();
      });
    });

    test('counts only busy reads in a row', () {
      fakeAsync((async) {
        final answers = <Result<List<WalletUtxo>, CoinsFailure>>[
          for (var round = 0; round < 2; round++) ...[
            for (var i = 0; i < 4; i++) const Err(CoinsBusyFailure()),
            Ok([walletUtxoFixture()]),
          ],
        ];
        var loadCalls = 0;
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => answers[loadCalls++]);
        final cubit = buildCubit();

        cubit.load();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 12));
        async.flushMicrotasks();
        expect(cubit.state.status, CoinsStatus.ready);

        cubit.load();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 12));
        async.flushMicrotasks();

        expect(loadCalls, 10);
        expect(cubit.state.status, CoinsStatus.ready);
        expect(cubit.state.failure, isNull);
        cubit.close();
        async.flushMicrotasks();
      });
    });

    test('a read started by hand cancels a pending retry', () {
      fakeAsync((async) {
        final answers = <Result<List<WalletUtxo>, CoinsFailure>>[
          const Err(CoinsBusyFailure()),
          Ok([walletUtxoFixture()]),
        ];
        var loadCalls = 0;
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => answers[loadCalls++]);
        final cubit = buildCubit();

        cubit.load();
        async.flushMicrotasks();
        cubit.load();
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 10));
        async.flushMicrotasks();

        expect(loadCalls, 2);
        expect(cubit.state.status, CoinsStatus.ready);
        cubit.close();
        async.flushMicrotasks();
      });
    });

    test('a busy read that ends after close schedules nothing', () {
      fakeAsync((async) {
        final pending = Completer<Result<List<WalletUtxo>, CoinsFailure>>();
        var loadCalls = 0;
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) {
              loadCalls++;
              return pending.future;
            });
        final cubit = buildCubit();

        cubit.load();
        async.flushMicrotasks();
        cubit.close();
        pending.complete(const Err(CoinsBusyFailure()));
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 10));
        async.flushMicrotasks();

        expect(loadCalls, 1);
      });
    });
  });

  test('refresh syncs before reloading coins', () async {
    when(() => getUtxos.execute(walletId: any(named: 'walletId')))
        .thenAnswer((_) async => const Ok([]));
    final cubit = buildCubit();

    await cubit.refresh();

    verifyInOrder([
      () => refreshCoins.execute(walletId: any(named: 'walletId')),
      () => getUtxos.execute(walletId: walletId),
    ]);
    await cubit.close();
  });

  group('selection', () {
    test('toggle adds and removes outpoints', () async {
      final cubit = buildCubit();
      cubit.enterSelect();
      cubit.toggle('tx:0');
      expect(cubit.state.selectedOutpoints, {'tx:0'});
      cubit.toggle('tx:0');
      expect(cubit.state.selectedOutpoints, isEmpty);
      await cubit.close();
    });

    test('selectAllUnfrozen selects only unfrozen visible coins', () async {
      final utxos = [
        walletUtxoFixture(sats: 100, txId: 'a', isFrozen: false),
        walletUtxoFixture(sats: 200, txId: 'b', isFrozen: true),
      ];
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok(utxos));

      final cubit = buildCubit();
      await cubit.load();
      cubit.enterSelect();
      cubit.selectAllUnfrozen();

      expect(cubit.state.selectedOutpoints, {'a:0'});
      await cubit.close();
    });

    test('reload silently prunes a vanished selected outpoint', () async {
      final initial = [
        walletUtxoFixture(txId: 'a'),
        walletUtxoFixture(txId: 'b'),
      ];
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok(initial));

      final cubit = buildCubit();
      await cubit.load();
      cubit.enterSelect();
      cubit.toggle('a:0');
      cubit.toggle('b:0');
      expect(cubit.state.selectedOutpoints, {'a:0', 'b:0'});

      // 'b' is spent — gone from the next load.
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok([walletUtxoFixture(txId: 'a')]));
      await cubit.load();

      expect(cubit.state.selectedOutpoints, {'a:0'});
      await cubit.close();
    });
  });

  group('freeze / unfreeze', () {
    test(
      'a busy reload after a freeze hides the list until it reads again',
      () {
        fakeAsync((async) {
          final before = [walletUtxoFixture(txId: 'a')];
          final after = [walletUtxoFixture(txId: 'a', isFrozen: true)];
          final answers = <Result<List<WalletUtxo>, CoinsFailure>>[
            Ok(before),
            const Err(CoinsBusyFailure()),
            Ok(after),
          ];
          var loadCalls = 0;
          when(() => getUtxos.execute(walletId: any(named: 'walletId')))
              .thenAnswer((_) async => answers[loadCalls++]);
          when(
            () => freezeUtxos.execute(
              walletId: any(named: 'walletId'),
              outpoints: any(named: 'outpoints'),
            ),
          ).thenAnswer((_) async => const Ok(null));
          final cubit = buildCubit();
          cubit.load();
          async.flushMicrotasks();
          expect(cubit.state.status, CoinsStatus.ready);

          bool? ok;
          cubit.freeze(['a:0']).then((value) => ok = value);
          async.flushMicrotasks();

          expect(ok, isTrue);
          expect(cubit.state.status, CoinsStatus.loading);

          async.elapse(const Duration(seconds: 3));
          async.flushMicrotasks();

          expect(loadCalls, 3);
          expect(cubit.state.status, CoinsStatus.ready);
          expect(cubit.state.utxos, after);
          cubit.close();
          async.flushMicrotasks();
        });
      },
    );

    test('freeze success reloads and exits selection', () async {
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok([walletUtxoFixture(txId: 'a')]));
      when(
        () => freezeUtxos.execute(
          walletId: any(named: 'walletId'),
          outpoints: any(named: 'outpoints'),
        ),
      ).thenAnswer((_) async => const Ok(null));

      final cubit = buildCubit();
      await cubit.load();
      cubit.enterSelect();
      cubit.toggle('a:0');

      final ok = await cubit.freeze(['a:0']);

      expect(ok, isTrue);
      expect(cubit.state.selecting, isFalse);
      expect(cubit.state.selectedOutpoints, isEmpty);
      expect(cubit.state.failure, isNull);
      verify(
        () => freezeUtxos.execute(
          walletId: walletId,
          outpoints: [(txId: 'a', vout: 0)],
        ),
      ).called(1);
      await cubit.close();
    });

    test('freeze failure holds error and preserves selection', () async {
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok([walletUtxoFixture(txId: 'a')]));
      when(
        () => freezeUtxos.execute(
          walletId: any(named: 'walletId'),
          outpoints: any(named: 'outpoints'),
        ),
      ).thenAnswer((_) async => const Err(CoinsFreezeFailure()));

      final cubit = buildCubit();
      await cubit.load();
      cubit.enterSelect();
      cubit.toggle('a:0');

      final ok = await cubit.freeze(['a:0']);

      // Returns false on failure so the UI can gate the success toast on the
      // return value rather than re-reading state.failure (which the listener
      // clears before the awaiting caller resumes).
      expect(ok, isFalse);
      expect(cubit.state.selecting, isTrue);
      expect(cubit.state.selectedOutpoints, {'a:0'});
      expect(cubit.state.failure, isA<CoinsFreezeFailure>());
      await cubit.close();
    });

    test('unfreeze failure holds error and preserves selection', () async {
      when(() => getUtxos.execute(walletId: any(named: 'walletId'))).thenAnswer(
        (_) async => Ok([walletUtxoFixture(txId: 'a', isFrozen: true)]),
      );
      when(
        () => unfreezeUtxos.execute(
          walletId: any(named: 'walletId'),
          outpoints: any(named: 'outpoints'),
        ),
      ).thenAnswer((_) async => const Err(CoinsUnfreezeFailure()));

      final cubit = buildCubit();
      await cubit.load();
      cubit.enterSelect();
      cubit.toggle('a:0');

      final ok = await cubit.unfreeze(['a:0']);

      expect(ok, isFalse);
      expect(cubit.state.selecting, isTrue);
      expect(cubit.state.selectedOutpoints, {'a:0'});
      expect(cubit.state.failure, isA<CoinsUnfreezeFailure>());
      await cubit.close();
    });
  });

  group('reactive refresh via sync streams', () {
    test('started sets syncing=true; finished triggers debounced reload', () {
      fakeAsync((async) {
        var loadCalls = 0;
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) async {
              loadCalls++;
              return Ok([walletUtxoFixture()]);
            });

        final cubit = buildCubit();

        // Sync started → syncing flips true.
        startedController.add(walletId);
        async.flushMicrotasks();
        expect(cubit.state.syncing, isTrue);

        // Sync finished → reload only after the debounce window.
        finishedController.add(walletId);
        async.flushMicrotasks();
        expect(loadCalls, 0);

        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(loadCalls, 1);

        cubit.close();
        async.flushMicrotasks();
      });
    });

    test('rapid finished events collapse to a single reload (debounce)', () {
      fakeAsync((async) {
        var loadCalls = 0;
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) async {
              loadCalls++;
              return Ok([walletUtxoFixture()]);
            });

        final cubit = buildCubit();

        finishedController.add(walletId);
        async.elapse(const Duration(seconds: 1));
        finishedController.add(walletId);
        async.elapse(const Duration(seconds: 1));
        finishedController.add(walletId);

        // Only the last timer survives; advance past it.
        async.elapse(const Duration(seconds: 3));
        async.flushMicrotasks();
        expect(loadCalls, 1);

        cubit.close();
        async.flushMicrotasks();
      });
    });
  });

  group('filters', () {
    test('clearFilters preserves the current sort', () async {
      final cubit = buildCubit();
      cubit.applyFilter(
        const CoinsFilter(
          sort: CoinsSort.amountAsc,
          frozen: FrozenFilter.frozen,
        ),
      );
      cubit.clearFilters();
      expect(cubit.state.filter.sort, CoinsSort.amountAsc);
      expect(cubit.state.filter.hasActiveFilter, isFalse);
      await cubit.close();
    });

    test('a coin the filter hides leaves the selection', () async {
      final utxos = [
        walletUtxoFixture(sats: 100, txId: 'a', isFrozen: false),
        walletUtxoFixture(sats: 200, txId: 'b', isFrozen: true),
      ];
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok(utxos));

      final cubit = buildCubit();
      await cubit.load();
      cubit.enterSelect();
      cubit.toggle('a:0');
      cubit.toggle('b:0');
      cubit.applyFilter(const CoinsFilter(frozen: FrozenFilter.frozen));
      expect(cubit.state.selectedOutpoints, {'b:0'});
      expect(cubit.state.selectedUtxos, hasLength(1));

      cubit.clearFilters();
      expect(cubit.state.selectedOutpoints, {'b:0'});
      await cubit.close();
    });
  });

  group('labels', () {
    Label output(String text, String txId) => Label(
      id: text.hashCode,
      type: LabelType.output,
      label: text,
      reference: '$txId:0',
    );

    WalletUtxo labelled(String txId, List<String> labels) =>
        walletUtxoFixture(txId: txId)
            .copyWith(labels: [for (final text in labels) output(text, txId)]);

    test('the shared labels are the ones every selected coin has', () async {
      when(() => getUtxos.execute(walletId: any(named: 'walletId'))).thenAnswer(
        (_) async => Ok([
          labelled('a', ['rent', 'cold', 'kyc']),
          labelled('b', ['cold', 'rent']),
        ]),
      );
      final cubit = buildCubit();
      await cubit.load();
      cubit.enterSelect();
      cubit.toggle('a:0');
      expect(cubit.state.selectedLabels, ['rent', 'cold', 'kyc']);
      cubit.toggle('b:0');
      expect(cubit.state.selectedLabels, ['rent', 'cold']);
      await cubit.close();
    });

    test(
      'adding labels every selected coin, reloads and keeps the selection',
      () async {
        when(
          () => getUtxos.execute(walletId: any(named: 'walletId')),
        ).thenAnswer((_) async => Ok([labelled('a', []), labelled('b', [])]));
        when(
          () => addLabel.execute(
            walletId: any(named: 'walletId'),
            outpoints: any(named: 'outpoints'),
            label: any(named: 'label'),
          ),
        ).thenAnswer((_) async => const Ok(null));
        final cubit = buildCubit();
        await cubit.load();
        cubit.enterSelect();
        cubit.toggle('a:0');
        cubit.toggle('b:0');

        expect(await cubit.addSelectedLabel('cold'), isTrue);

        verify(
          () => addLabel.execute(
            walletId: walletId,
            outpoints: [(txId: 'a', vout: 0), (txId: 'b', vout: 0)],
            label: 'cold',
          ),
        ).called(1);
        verify(() => getUtxos.execute(walletId: walletId)).called(2);
        expect(cubit.state.selectedOutpoints, {'a:0', 'b:0'});
        await cubit.close();
      },
    );

    test(
      'a removal that is not kept says so and puts no failure in state',
      () async {
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer(
              (_) async => Ok([
                labelled('a', ['cold']),
              ]),
            );
        when(
          () => removeLabel.execute(
            outpoints: any(named: 'outpoints'),
            label: any(named: 'label'),
          ),
        ).thenAnswer((_) async => const Err(CoinsLabelFailure()));
        final cubit = buildCubit();
        await cubit.load();
        cubit.enterSelect();
        cubit.toggle('a:0');

        expect(await cubit.removeSelectedLabel('cold'), isFalse);

        expect(cubit.state.failure, isNull);
        verify(() => getUtxos.execute(walletId: walletId)).called(2);
        await cubit.close();
      },
    );

    test('with nothing selected no label is written', () async {
      when(() => getUtxos.execute(walletId: any(named: 'walletId')))
          .thenAnswer((_) async => Ok([labelled('a', [])]));
      final cubit = buildCubit();
      await cubit.load();

      expect(await cubit.addSelectedLabel('cold'), isFalse);
      expect(await cubit.removeSelectedLabel('cold'), isFalse);

      verifyNever(
        () => addLabel.execute(
          walletId: any(named: 'walletId'),
          outpoints: any(named: 'outpoints'),
          label: any(named: 'label'),
        ),
      );
      await cubit.close();
    });

    test(
      'a coin a removal hides from the filter leaves the selection',
      () async {
        var stored = [
          labelled('a', ['cold']),
          labelled('b', ['cold']),
        ];
        when(() => getUtxos.execute(walletId: any(named: 'walletId')))
            .thenAnswer((_) async => Ok(stored));
        when(
          () => removeLabel.execute(
            outpoints: any(named: 'outpoints'),
            label: any(named: 'label'),
          ),
        ).thenAnswer((_) async {
          stored = [
            labelled('a', []),
            labelled('b', ['cold']),
          ];
          return const Ok(null);
        });
        final cubit = buildCubit();
        await cubit.load();
        cubit.applyFilter(cubit.state.filter.copyWith(labels: {'cold'}));
        cubit.enterSelect();
        cubit.toggle('a:0');

        expect(await cubit.removeSelectedLabel('cold'), isTrue);
        cubit.keepVisibleSelection();

        expect(cubit.state.selectedOutpoints, isEmpty);
        await cubit.close();
      },
    );
  });
}
