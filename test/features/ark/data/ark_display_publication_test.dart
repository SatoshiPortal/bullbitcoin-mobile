import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ark/ark.dart';
import 'package:bull_ark/ark_ui_setup.dart' show ArkDisplayData;
import 'package:bull_ark/ark_wallet_setup.dart';
import 'package:bull_ark/bull_ark.dart' show ArkFailure;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:sync/setup.dart';
import 'package:sync/sync.dart';

import '../../../core_test/wallet/support/sync_spend_fixture.dart';
import '../../../core_test/wallet/support/wallet_model.dart';

// Published test-vector account xpub. No signing or network is needed.
const _xpub =
    'tpubDC8msFGeGuwnKG9Upg7DM2b4DaRqg3CUZa5g8v2SRQ6K4NSkxUgd7HsL2XVWbVm39y'
    'BA4LAxysQAm397zwQSQoQgewGiYZqrA9DsP4zbQ1M';

const _model = PublicBdkWalletModel(
  id: 'ark-display-publication:regtest',
  network: BitcoinNetwork.regtest,
  externalDescriptor: 'wpkh($_xpub/0/*)',
  internalDescriptor: 'wpkh($_xpub/1/*)',
);

const _deadline = Duration(seconds: 5);

T _value<T, F extends Failure>(Result<T, F> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => fail('Unexpected ${failure.runtimeType}'),
};

/// Trusted pending change in the local BDK fixture, with no keys or relay.
void _seedChange(bdk.Wallet native) {
  final address = native
      .peekAddress(keychain: bdk.KeychainKind.internal, index: 0)
      .address;
  final script = address.scriptPubkey();
  final scriptBytes = script.toBytes();
  final amount = ByteData(8)..setUint64(0, 25000, Endian.little);
  final tx = bdk.Transaction(
    transactionBytes: Uint8List.fromList([
      2,
      0,
      0,
      0,
      1,
      ...List.filled(32, 0x44),
      0,
      0,
      0,
      0,
      0,
      255,
      255,
      255,
      255,
      1,
      ...amount.buffer.asUint8List(),
      scriptBytes.length,
      ...scriptBytes,
      0,
      0,
      0,
      0,
    ]),
  );
  try {
    native.applyUnconfirmedTxs(
      unconfirmedTxs: [bdk.UnconfirmedTx(tx: tx, lastSeen: 1)],
    );
  } finally {
    tx.dispose();
    script.dispose();
    address.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final account = ArkAccountId(
    parent: Fingerprint('00112233'),
    network: BitcoinNetwork.regtest,
    serverIdentity: 'fixture-server',
  );
  late SyncSpendFixture revisions;
  late SyncSpendFixture publication;
  late Wallet wallet;
  late int opens;

  setUp(() async {
    final directory = Directory.systemTemp.createTempSync('ark-display-wake-');
    addTearDown(() => directory.deleteSync(recursive: true));
    revisions = await SyncSpendFixture.open(directory.path, _model);
    addTearDown(revisions.close);
    // Separate read projections on the same local stores: a writer can
    // announce a new revision before the reader receives its native facts.
    publication = await SyncSpendFixture.open(directory.path, _model);
    addTearDown(publication.close);
    wallet = _value(await publication.runtime.loadWallet(publication.key));
    _value(await revisions.runtime.readRevision(revisions.key));
    opens = 0;
  });

  WalletArkDisplayData adapter({
    Future<Result<String, ArkFailure>> Function(ArkAccountId)? selectedSource,
    FutureOr<Wallet> Function(WalletKey)? selectWallet,
    SyncFailure? hydrationFailure,
  }) {
    final adapter = WalletArkDisplayData(
      runtime: revisions.runtime,
      openWallet: (key) async {
        opens++;
        return Ok((
          wallet: selectWallet == null ? wallet : await selectWallet(key),
          hydrationFailure: hydrationFailure,
        ));
      },
      account: account,
      currencyChanges: const Stream.empty(),
      selectedSource: selectedSource ?? (_) async => Ok(wallet.key.id),
      currency: () async => '', // No price request is needed for these tests.
      walletName: (_) async => null,
      isActive: () => true,
    );
    addTearDown(adapter.close);
    return adapter;
  }

  Future<ArkDisplayData> read(WalletArkDisplayData adapter) async =>
      _value(await adapter.read(account));

  Future<SyncSpendFixture> otherSource() async {
    final directory = Directory.systemTemp.createTempSync('ark-other-source-');
    addTearDown(() => directory.delete(recursive: true));
    final fixture = await SyncSpendFixture.open(
      directory.path,
      const PublicBdkWalletModel(
        id: 'ark-other-source:regtest',
        network: BitcoinNetwork.regtest,
        externalDescriptor: 'wpkh($_xpub/0/*)',
        internalDescriptor: 'wpkh($_xpub/1/*)',
      ),
    );
    addTearDown(fixture.close);
    return fixture;
  }

  Future<void> publishPolicy(Wallet source, String hash) async {
    final before = source.snapshot;
    final changed = source.snapshots
        .firstWhere((value) => value != null && !identical(value, before))
        .timeout(_deadline);
    _value(await source.coins.freeze((txId: hash * 64, vout: 0)));
    await changed;
  }

  test(
    'native publication wakes the display again after a revision event',
    () async {
      final display = adapter();
      final wakes = StreamIterator(display.changes(account));
      addTearDown(wakes.cancel);
      final revisionWake = wakes.moveNext();
      final nativeRevisions = <WalletRevision>[];
      final subscription = revisions.runtime.changes.stream.listen(
        nativeRevisions.add,
      );
      addTearDown(subscription.cancel);
      await pumpEventQueue(times: 1);
      expect(opens, 0);
      expect((await read(display)).available, Sats.zero);
      final r0 = wallet.snapshot;
      await pumpEventQueue(times: 1);
      expect(nativeRevisions, isEmpty);

      revisions.onStore(_seedChange);
      _value(await revisions.runtime.receive(revisions.key, advance: true));
      expect(await revisionWake.timeout(_deadline), isTrue);
      expect(wallet.snapshot, same(r0));
      expect((await read(display)).available, Sats.zero);

      final publicationWake = wakes.moveNext();
      final r1 = _value(await wallet.load());
      expect(wallet.snapshot, isNot(same(r0)));
      expect(wallet.snapshot?.balances.spendableSat, BigInt.from(25000));
      expect(await publicationWake.timeout(_deadline), isTrue);
      expect((await read(display)).available, Sats.fromInt(25000));
      expect(nativeRevisions, [r1]);
      expect(opens, 3);
      await wakes.cancel();
      await display.close();
    },
  );

  test('a same-stamp policy publication wakes the display', () async {
    final display = adapter();
    final wakes = StreamIterator(display.changes(account));
    addTearDown(wakes.cancel);
    final wake = wakes.moveNext();
    expect((await read(display)).available, Sats.zero);
    final before = _value(await revisions.runtime.readRevision(revisions.key));
    final snapshot = wallet.snapshot;
    _value(await wallet.coins.freeze((txId: 'a' * 64, vout: 0)));
    await wallet.snapshots
        .firstWhere((value) => value != null && !identical(value, snapshot))
        .timeout(_deadline);
    expect(
      _value(await revisions.runtime.readRevision(revisions.key)).stamp,
      before.stamp,
    );
    expect(await wake.timeout(_deadline), isTrue);
    expect(opens, 1); // The subscription does not run the read.
    await wakes.cancel();
    await display.close();
  });

  test('a cold Busy read can still observe the first publication', () async {
    final fixture = await otherSource();
    final cold = _value(await fixture.runtime.wallet(fixture.key));
    expect(cold.snapshot, isNull);
    final display = adapter(
      selectedSource: (_) async => Ok(cold.key.id),
      selectWallet: (_) => cold,
      hydrationFailure: const SyncBusyFailure(),
    );
    final wakes = StreamIterator(display.changes(account));
    addTearDown(wakes.cancel);
    final wake = wakes.moveNext();
    expect(await display.read(account), isA<Err<ArkDisplayData, ArkFailure>>());
    await pumpEventQueue(times: 1);
    _value(await cold.load());
    expect(await wake.timeout(_deadline), isTrue);
    expect(opens, 1);
    await wakes.cancel();
  });

  test('source replacement ignores a late open and closing stops publication wakes', () async {
    final fixture = await otherSource();
    final replacement = _value(await fixture.runtime.loadWallet(fixture.key));
    var selected = wallet.key.id;
    var holdOld = false;
    final oldOpening = Completer<void>();
    final releaseOld = Completer<void>();
    addTearDown(() {
      if (!releaseOld.isCompleted) releaseOld.complete();
    });
    final display = adapter(
      selectedSource: (_) async => Ok(selected),
      selectWallet: (key) async {
        if (key == replacement.key) return replacement;
        if (holdOld) {
          oldOpening.complete();
          await releaseOld.future;
        }
        return wallet;
      },
    );
    var signals = 0;
    final replacementWake = Completer<void>();
    final ended = Completer<void>();
    final subscription = display.changes(account).listen((_) {
      signals++;
      if (!replacementWake.isCompleted) replacementWake.complete();
    }, onDone: ended.complete);
    addTearDown(subscription.cancel);
    expect((await read(display)).walletId, wallet.key.id);
    holdOld = true;
    final lateRead = display.read(account);
    await oldOpening.future.timeout(_deadline);
    selected = replacement.key.id;
    expect((await read(display)).walletId, replacement.key.id);
    releaseOld.complete();
    expect(await lateRead, isA<Err<ArkDisplayData, ArkFailure>>());

    await publishPolicy(wallet, 'b');
    await pumpEventQueue(times: 1);
    expect(signals, 0);
    await publishPolicy(replacement, 'c');
    await replacementWake.future.timeout(_deadline);
    expect(signals, 1);
    expect(opens, 3);

    await display.close();
    await ended.future;
    await publishPolicy(replacement, 'd');
    await pumpEventQueue(times: 1);
    expect(signals, 1);
    expect(opens, 3);
  });

  test(
    'a revision committed during the last selection lookup masks the amount',
    () async {
      final checkingSelection = Completer<void>();
      final releaseSelection = Completer<void>();
      addTearDown(() {
        if (!releaseSelection.isCompleted) releaseSelection.complete();
      });
      var selections = 0;
      final display = adapter(
        selectedSource: (_) async {
          if (++selections == 2) {
            checkingSelection.complete();
            await releaseSelection.future;
          }
          return Ok(wallet.key.id);
        },
      );
      final before = _value(
        await revisions.runtime.readRevision(revisions.key),
      );
      final snapshot = wallet.snapshot;
      final reading = read(display);
      try {
        await checkingSelection.future.timeout(_deadline);
        _value(await revisions.runtime.receive(revisions.key, advance: true));
        final after = _value(
          await revisions.runtime.readRevision(revisions.key),
        );
        expect(after.stamp.sameLifecycle(before.stamp), isTrue);
        expect(after.stamp.isAtOrAfter(before.stamp), isTrue);
        expect(after.stamp, isNot(before.stamp));
        expect(wallet.snapshot, same(snapshot));
      } finally {
        releaseSelection.complete();
      }
      expect((await reading).available, isNull);
    },
  );
}
