import 'package:sync/src/data/write/datasources/bdk_electrum_datasource.dart';
import 'package:sync/src/data/write/sync/bitcoin_sync_pass.dart';
import 'package:sync/src/data/write/sync/sync_pass.dart';
import 'package:sync/src/data/read/persisted_wallet_readiness.dart';
import 'package:sync/src/data/datasources/spend_gate_store_datasource.dart';
import 'package:sync/src/data/native_store_paths.dart';
import 'package:sync/src/data/write/native_wallet_writer_repository.dart';
import 'package:sync/src/data/datasources/revision_store_datasource.dart';
import 'package:sync/src/data/sqlite_wallet_revision_reader.dart';
import 'package:sync/src/domain/spend.dart' show signedForGeneration;
import 'package:sync/testing.dart' show MemoryFreezeStore;

import 'support/connections.dart';
import 'support/regtest_wallet.dart';

import 'package:sync/write.dart';
import 'package:sync/src/data/read/wallet_snapshot_reader.dart';
import 'package:sync/src/data/write/writer_lock.dart';
import 'package:sync/src/data/write/writer_session.dart';
import 'package:sync/src/data/write/writer_sync_operation.dart';
import 'package:sync/src/data/write/native_write_session.dart';
import 'package:sync/src/data/lease_diagnostics.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';
import 'package:sync/src/data/write/datasources/electrum_cache_datasource.dart';

import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:rust_bindings/bdk.dart' as bdk;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/electrum_fixture.dart';

const _testMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

(String, String) _descriptors() {
  final secretKey = bdk.DescriptorSecretKey(
    networkKind: bdk.NetworkKind.test,
    mnemonic: bdk.Mnemonic.fromString(mnemonic: _testMnemonic),
    password: null,
  );
  String derive(bdk.KeychainKind keychain) => bdk.Descriptor.newBip84(
    secretKey: secretKey,
    keychainKind: keychain,
    networkKind: bdk.NetworkKind.test,
  ).toString();
  return (
    derive(bdk.KeychainKind.external_),
    derive(bdk.KeychainKind.internal),
  );
}

final class _Wallet {
  final bdk.Wallet wallet;
  final bdk.Persister persister;

  _Wallet(this.wallet, this.persister);

  factory _Wallet.open(String path) {
    final (external, internal) = _descriptors();
    final existed = File(path).existsSync();
    final persister = bdk.Persister.newSqlite(path: path);
    final e = bdk.Descriptor(
      descriptor: external,
      networkKind: bdk.NetworkKind.test,
    );
    final i = bdk.Descriptor(
      descriptor: internal,
      networkKind: bdk.NetworkKind.test,
    );
    final wallet = existed
        ? bdk.Wallet.load(
            descriptor: e,
            changeDescriptor: i,
            persister: persister,
            lookahead: 25,
          )
        : bdk.Wallet(
            descriptor: e,
            changeDescriptor: i,
            network: bdk.Network.testnet,
            persister: persister,
            lookahead: 25,
          );
    return _Wallet(wallet, persister);
  }

  void close() {
    wallet.dispose();
    persister.dispose();
  }
}

String _hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

List<int> _bytes(String hex) => [
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
];

/// The Electrum script hash of a script, as a server names it.
String _scripthash(String scriptHex) =>
    _hex(sha256.convert(_bytes(scriptHex)).bytes.reversed.toList());

final class _PausedFixtureConnection implements WalletConnectionPort {
  final String url;

  _PausedFixtureConnection(this.url);

  @override
  Future<Result<T, SyncFailure>> run<T>({
    required Network network,
    required Future<Result<T, SyncFailure>> Function(WalletConnection)
    operation,
    required bool Function(SyncFailure) mayRetry,
  }) => operation(
    WalletConnection(
      url: url,
      // A contended writer must exhaust its 1 s admission wait before the
      // deliberate pause can end through an Electrum timeout.
      timeout: const Duration(seconds: 8),
      retry: 0,
      stopGap: 20,
      validateDomain: false,
    ),
  );
}

final class _ApplyFixtureUpdate implements WriterSyncOperation {
  final void Function() apply;

  _ApplyFixtureUpdate(this.apply);

  @override
  Future<Result<void, SyncFailure>> execute(
    PublicWalletDescriptor descriptor, {
    required int? issuedReceiveIndex,
  }) async {
    apply();
    return const Ok(null);
  }
}

/// A validly signed spend of [input] from the wallet stored at [path], paying
/// [sats] to [scriptHex], a foreign script when omitted. BDK drops an
/// unconfirmed transaction whose owned inputs fail script verification, so the
/// witness must be real. Another [sats] value or [scriptHex] yields a
/// conflicting spend of the same outpoint; [sats] leaves no change only when it
/// is exactly 1000 sat below the spent input.
Uint8List _replacementSpend(
  String path,
  Outpoint input,
  int sats, {
  String? scriptHex,
}) {
  final open = _Wallet.open(path);
  final mnemonic = bdk.Mnemonic.fromString(mnemonic: _testMnemonic);
  final secret = bdk.DescriptorSecretKey(
    networkKind: bdk.NetworkKind.test,
    mnemonic: mnemonic,
    password: null,
  );
  final signers = [
    for (final keychain in [
      bdk.KeychainKind.external_,
      bdk.KeychainKind.internal,
    ])
      bdk.SignersContainer.fromDescriptor(
        descriptor: bdk.Descriptor.newBip84(
          secretKey: secret,
          keychainKind: keychain,
          networkKind: bdk.NetworkKind.test,
        ),
      ),
  ];
  final recipient = bdk.Script(
    rawOutputScript: Uint8List.fromList(
      _bytes(scriptHex ?? '0014${'ab' * 20}'),
    ),
  );
  final outpoint = bdk.OutPoint(
    txid: bdk.Txid.fromString(hex: input.txId),
    vout: input.vout,
  );
  try {
    final psbt = bdk.TxBuilder()
        .addUtxo(outpoint: outpoint)
        .manuallySelectedOnly()
        .addRecipient(
          script: recipient,
          amount: bdk.Amount.fromSat(satoshi: sats),
        )
        .feeAbsolute(feeAmount: bdk.Amount.fromSat(satoshi: 1000))
        .finish(wallet: open.wallet);
    try {
      expect(
        open.wallet.signWithSigners(
          psbt: psbt,
          signers: signers,
          signOptions: null,
        ),
        isTrue,
      );
      final tx = psbt.extractTx();
      try {
        return Uint8List.fromList(tx.serialize());
      } finally {
        tx.dispose();
      }
    } finally {
      psbt.dispose();
    }
  } finally {
    recipient.dispose();
    for (final signer in signers) {
      signer.dispose();
    }
    secret.dispose();
    mnemonic.dispose();
    open.close();
  }
}

/// [raw] with one byte of its first witness item flipped, so the signatures no
/// longer verify while the transaction id, which does not commit to witnesses,
/// stays the same. [raw] must be the segwit serialization of a single-input
/// spend.
Uint8List _invalidWitnessCopy(Uint8List raw) {
  if (raw.length < 6 || raw[4] != 0 || raw[5] != 1) {
    throw StateError('not a segwit transaction');
  }
  var i = 6;
  final inputs = raw[i++];
  for (var input = 0; input < inputs; input++) {
    i += 36; // previous outpoint
    final scriptSig = raw[i++];
    i += scriptSig + 4; // script sig and sequence
  }
  final outputs = raw[i++];
  for (var output = 0; output < outputs; output++) {
    i += 8; // value
    final script = raw[i++];
    i += script;
  }
  final items = raw[i++];
  final length = raw[i++];
  if (items == 0 || length == 0 || length >= 0xfd) {
    throw StateError('no single-byte-length witness item');
  }
  final copy = Uint8List.fromList(raw);
  copy[i] ^= 0xff;
  return copy;
}

final class _NoInputReservations implements InputReservationPort {
  @override
  Future<Result<List<InputReservation>, SyncFailure>> reservations() async =>
      const Ok([]);
}

final class _ReservedAddresses implements ReservedAddressPort {
  final Set<String> addresses = {};

  @override
  Future<Result<bool, SyncFailure>> isReserved(
    WalletKey key,
    String address,
  ) async => Ok(addresses.contains(address));
}

Map<String, String> _walletScripts() {
  final dir = Directory.systemTemp.createTempSync('wts_cache_scripts_');
  final open = _Wallet.open('${dir.path}/w.sqlite');
  try {
    String script(bdk.KeychainKind keychain, int index) => _hex(
      open.wallet
          .peekAddress(keychain: keychain, index: index)
          .address
          .scriptPubkey()
          .toBytes(),
    );
    return {
      for (var i = 0; i < 6; i++)
        'ext$i': script(bdk.KeychainKind.external_, i),
      for (var i = 0; i < 3; i++) 'int$i': script(bdk.KeychainKind.internal, i),
    };
  } finally {
    open.close();
    dir.deleteSync(recursive: true);
  }
}

/// The wallet's view of each fixture transaction, in the fixture's format.
Map<String, String> _observe(bdk.Wallet wallet, Map<String, String> ids) => {
  for (final MapEntry(key: name, value: txid) in ids.entries)
    if (wallet.getTx(txid: bdk.Txid.fromString(hex: txid)) case final tx?)
      name: switch (tx.chainPosition) {
        bdk.ConfirmedChainPosition(:final confirmationBlockTime) =>
          'confirmed@${confirmationBlockTime.blockId.height}:'
              '${confirmationBlockTime.blockId.hash.toString().substring(0, 8)}',
        _ => 'mempool',
      },
};

({int? seen, int? evicted}) _mempoolTimes(String path, String txid) {
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    final row = db.select(
      'SELECT last_seen, last_evicted FROM bdk_txs WHERE txid = ?',
      [txid],
    ).single;
    return (
      seen: row['last_seen'] as int?,
      evicted: row['last_evicted'] as int?,
    );
  } finally {
    db.close();
  }
}

/// The ids of [ids] the wallet holds as canonical transactions, confirmed or
/// unconfirmed.
Set<String> _canonicalAmong(bdk.Wallet wallet, Set<String> ids) {
  final transactions = wallet.transactions();
  try {
    final found = <String>{};
    for (final transaction in transactions) {
      final txid = transaction.transaction.computeTxid();
      try {
        final hex = txid.toString();
        if (ids.contains(hex)) found.add(hex);
      } finally {
        txid.dispose();
      }
    }
    return found;
  } finally {
    for (final transaction in transactions) {
      transaction.transaction.dispose();
      if (transaction.chainPosition case bdk.ConfirmedChainPosition(
        :final confirmationBlockTime,
        :final transitively,
      )) {
        confirmationBlockTime.blockId.hash.dispose();
        transitively?.dispose();
      }
    }
  }
}

/// The outpoints [txid] spends in [wallet], freed from their native handles.
Set<String> _walletInputs(bdk.Wallet wallet, String txid) {
  final id = bdk.Txid.fromString(hex: txid);
  try {
    final tx = wallet.getTx(txid: id);
    if (tx == null) return <String>{};
    try {
      final inputs = <String>{};
      for (final input in tx.transaction.input()) {
        inputs.add('${input.previousOutput.txid}:${input.previousOutput.vout}');
        input.previousOutput.txid.dispose();
        input.scriptSig.dispose();
      }
      return inputs;
    } finally {
      tx.transaction.dispose();
      if (tx.chainPosition case bdk.ConfirmedChainPosition(
        :final confirmationBlockTime,
        :final transitively,
      )) {
        confirmationBlockTime.blockId.hash.dispose();
        transitively?.dispose();
      }
    }
  } finally {
    id.dispose();
  }
}

/// Releases every handle carried by wallet events returned from an update.
void _disposeWalletEvents(List<bdk.WalletEvent> events) {
  for (final event in events) {
    if (event is bdk.ChainTipChangedWalletEvent) {
      event.oldTip.hash.dispose();
      event.newTip.hash.dispose();
    } else if (event is bdk.TxConfirmedWalletEvent) {
      event.txid.dispose();
      event.tx.dispose();
      event.blockTime.blockId.hash.dispose();
      event.oldBlockTime?.blockId.hash.dispose();
    } else if (event is bdk.TxUnconfirmedWalletEvent) {
      event.txid.dispose();
      event.tx.dispose();
      event.oldBlockTime?.blockId.hash.dispose();
    } else if (event is bdk.TxReplacedWalletEvent) {
      event.txid.dispose();
      event.tx.dispose();
      for (final conflict in event.conflicts) {
        conflict.txid.dispose();
      }
    } else if (event is bdk.TxDroppedWalletEvent) {
      event.txid.dispose();
      event.tx.dispose();
    } else if (event is bdk.TxRejectedWalletEvent) {
      event.txid.dispose();
      event.tx.dispose();
    }
  }
}

const _walletFiles = ['', '-wal', '-shm', '-journal'];

Set<String> _openWalletFiles(String path) => _walletFileHandles(path).toSet();

List<String> _walletFileHandles(String path) {
  if (!Platform.isLinux) return [];
  final open = <String>[];
  for (final fd in Directory(
    '/proc/self/fd',
  ).listSync(followLinks: false).whereType<Link>()) {
    try {
      final target = fd.targetSync();
      if (_walletFiles.any(
        (suffix) =>
            target == '$path$suffix' || target == '$path$suffix (deleted)',
      )) {
        open.add(target);
      }
    } on PathNotFoundException {
      // The descriptor used to enumerate /proc/self/fd is already closed.
    }
  }
  return open;
}

/// One full scan with a fresh client, the way the app syncs, optionally
/// through the cache.
void _scan(ElectrumFixture fixture, String path, {required bool cached}) {
  final open = _Wallet.open(path);
  final cache = cached ? ElectrumCacheDatasource.open(path) : null;
  final client = bdk.ElectrumClient(
    url: fixture.url,
    socks5: null,
    timeout: 5,
    retry: 0,
    validateDomain: false,
  );
  final electrum = BdkElectrumDatasource(client);
  try {
    open.wallet.revealAddressesTo(
      keychain: bdk.KeychainKind.external_,
      index: 2,
    );
    open.wallet.revealAddressesTo(
      keychain: bdk.KeychainKind.internal,
      index: 0,
    );
    if (cache != null) prefillFromCache(cache, electrum, open.wallet);
    final update = client.fullScan(
      request: open.wallet.startFullScan().build(),
      stopGap: 20,
      batchSize: 50,
      fetchPrevTxouts: true,
    );
    open.wallet.applyUpdate(update: update);
    open.wallet.persist(persister: open.persister);
    if (cache != null) rememberParents(cache, electrum, open.wallet);
  } finally {
    client.dispose();
    cache?.close();
    open.close();
  }
}

typedef _Run = ({
  Map<String, String> seen,
  Map<String, String> truth,
  FixtureRequests requests,
});

Future<_Run> _run(
  ElectrumFixture fixture,
  String scenario, {
  required bool cached,
}) async {
  final dir = Directory.systemTemp.createTempSync('wts_cache_');
  try {
    final path = '${dir.path}/w.sqlite';
    await fixture.load(scenario, 0);
    _scan(fixture, path, cached: cached);
    final phase = await fixture.load(scenario, 1);
    await fixture.requests();
    _scan(fixture, path, cached: cached);
    final requests = await fixture.requests();
    final reopened = _Wallet.open(path);
    try {
      return (
        seen: _observe(reopened.wallet, phase.ids),
        truth: phase.truth,
        requests: requests,
      );
    } finally {
      reopened.close();
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ElectrumFixture fixture;

  setUpAll(() async => fixture = await ElectrumFixture.start(_walletScripts()));
  final logs = Directory.systemTemp.createTempSync('sync_logs_');
  setUpAll(() {
    log = Logger.replace(directory: logs);
  });
  tearDownAll(() async {
    fixture.close();
    await log.flush();
    logs.deleteSync(recursive: true);
  });

  group('writer operation', () {
    late Directory dir;
    late BitcoinWalletDescriptor descriptor;
    late String path;
    late FixtureConnections connections;
    late ElectrumSync sync;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('electrum_writer_');
      final (external, internal) = _descriptors();
      descriptor = BitcoinWalletDescriptor(
        key: WalletKey(id: 'installed-wallet', network: BitcoinNetwork.testnet),
        scriptType: ScriptType.bip84,
        origin: 'fixture',
        externalDescriptor: external,
        internalDescriptor: internal,
      );
      path = nativeWalletStoragePath(dir.path, descriptor.key);
      final installed = _Wallet.open(path);
      installed.wallet.revealAddressesTo(
        keychain: bdk.KeychainKind.external_,
        index: 2,
      );
      installed.wallet.revealAddressesTo(
        keychain: bdk.KeychainKind.internal,
        index: 0,
      );
      installed.wallet.persist(persister: installed.persister);
      installed.close();
      connections = FixtureConnections([fixture.url]);
      sync = foregroundSync(dir.path, connections);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    SyncCompletion completed(Result<SyncCompletion, SyncFailure> result) =>
        switch (result) {
          Ok(:final value) => value,
          Err(:final failure) => throw StateError(
            'Unexpected ${failure.runtimeType}',
          ),
        };

    test('discovery does not retain a payment first seen by FULL and absent in REVEALED', () async {
      final phase = await fixture.load('S10-no-change', 0);
      final txid = phase.ids['T2'] ?? fail('Missing fixture payment');
      final priorIncome = phase.ids['T1'] ?? fail('Missing confirmed funding');
      completed(await sync.execute(descriptor));
      final initial = _Wallet.open(path);
      try {
        expect(_observe(initial.wallet, {'T2': txid}), isEmpty);
        expect(initial.wallet.balance().total.toSat(), 100000);
      } finally {
        initial.close();
      }
      Map<String, String> disk() => {
        for (final suffix in _walletFiles)
          if (File('$path$suffix').existsSync())
            suffix: sha256
                .convert(File('$path$suffix').readAsBytesSync())
                .toString(),
      };
      final before = disk();
      await fixture.requests();
      await fixture.replaceMempoolAfterScans(0, [txid]);
      final full = await fixture.pauseNextHistory();
      final syncing = foregroundSync(
        dir.path,
        _PausedFixtureConnection(fixture.url),
      ).execute(descriptor, discover: true, collectIncoming: true);
      try {
        await full.reached.timeout(const Duration(seconds: 5));
        expect(_openWalletFiles(path), isEmpty);
        expect(disk(), before);
        await fixture.replaceMempoolAfterScans(0, []);
      } finally {
        await full.resume();
        await syncing;
      }
      final result = completed(await syncing);
      final reopened = _Wallet.open(path);
      try {
        expect(_observe(reopened.wallet, {'T2': txid}), isEmpty);
        expect(reopened.wallet.balance().total.toSat(), 100000);
      } finally {
        reopened.close();
      }
      final incoming =
          result.incomingTxids ?? fail('Missing incoming observation');
      expect(incoming, {priorIncome});
      final times = _mempoolTimes(path, txid);
      expect(times.seen, isNotNull);
      expect(times.evicted, times.seen);
      expect(
        (await fixture.requests()).counts['blockchain.headers.subscribe'],
        2,
      );
    });

    for (final finalPresent in [true, false]) {
      test('detached scan uses the final mempool observation: '
          'present=$finalPresent', () async {
        final phase = await fixture.load('S9-mempool-then-confirmed', 0);
        final txid = phase.ids['T2'] ?? fail('Missing mempool payment');
        completed(await sync.execute(descriptor));
        final first = _Wallet.open(path);
        try {
          expect(_observe(first.wallet, {'T2': txid}), {'T2': 'mempool'});
        } finally {
          first.close();
        }
        await fixture.replaceMempoolAfterScans(0, finalPresent ? [] : [txid]);
        await fixture.requests();
        // Freeze the first mempool view before scheduling the second one.
        final pause = await fixture.pauseNextHistory();
        final syncing = foregroundSync(
          dir.path,
          _PausedFixtureConnection(fixture.url),
        ).execute(descriptor, discover: true);
        try {
          await pause.reached.timeout(const Duration(seconds: 5));
          await fixture.replaceMempoolAfterScans(0, finalPresent ? [txid] : []);
        } finally {
          await pause.resume();
          await syncing;
        }
        completed(await syncing);
        final times = _mempoolTimes(path, txid);
        expect(times.seen, isNotNull);
        expect(times.evicted, finalPresent ? isNull : times.seen);
        expect(
          (await fixture.requests()).counts['blockchain.headers.subscribe'],
          2,
          reason: 'A nonempty wallet must still perform both scans',
        );
        final reopened = _Wallet.open(path);
        try {
          expect(
            _observe(reopened.wallet, {'T2': txid}),
            finalPresent ? {'T2': 'mempool'} : isEmpty,
          );
          expect(
            reopened.wallet.balance().total.toSat(),
            finalPresent ? 150000 : 100000,
          );
        } finally {
          reopened.close();
        }
      });
    }

    test(
      'the second discovery request covers an index revealed by FULL',
      () async {
        await fixture.load('S10-no-change', 0);
        completed(await sync.execute(descriptor));
        final before = File(path).readAsBytesSync();
        final original = _Wallet.open(path);
        try {
          if (Platform.isLinux) expect(_openWalletFiles(path), contains(path));
          expect(
            original.wallet.derivationIndex(
              keychain: bdk.KeychainKind.external_,
            ),
            2,
          );
        } finally {
          original.close();
        }
        await fixture.requests();
        final phase = await fixture.load('unrevealed-mempool-payment', 0);
        final txid = phase.ids['T4'] ?? fail('Missing payment to index five');
        await fixture.replaceMempoolAfterScans(1, []);
        final revealed = await fixture.pauseNextHistory(scan: 2);
        final scanning = foregroundSync(
          dir.path,
          _PausedFixtureConnection(fixture.url),
        ).execute(descriptor, discover: true);
        try {
          await revealed.reached.timeout(const Duration(seconds: 5));
          expect(_openWalletFiles(path), isEmpty);
          expect(File(path).readAsBytesSync(), before);
        } finally {
          await revealed.resume();
          await scanning;
        }
        completed(await scanning);
        final read = _Wallet.open(path);
        try {
          expect(
            read.wallet.derivationIndex(keychain: bdk.KeychainKind.external_),
            5,
          );
          expect(_observe(read.wallet, {'T4': txid}), isEmpty);
        } finally {
          read.close();
        }
        expect(File(path).readAsBytesSync(), isNot(before));
        final times = _mempoolTimes(path, txid);
        expect(times.seen, isNotNull);
        expect(times.evicted, times.seen);
        final requests = await fixture.requests();
        expect(requests.counts['blockchain.headers.subscribe'], 2);
        expect(requests.counts['blockchain.scripthash.get_history'], 107);
      },
    );

    for (final delta in [false, true]) {
      test(
        'two engines with a delayed computed history response (delta=$delta)',
        () async {
          final phase = await fixture.load('S10-no-change', 0);
          final txid = phase.ids['T2'] ?? fail('Missing mempool payment');
          final basis =
              completed(await sync.execute(descriptor)).revision ??
              fail('Missing baseline revision');
          final a = foregroundSync(
            dir.path,
            _PausedFixtureConnection(fixture.url),
          );
          final b = foregroundSync(
            dir.path,
            _PausedFixtureConnection(fixture.url),
          );
          await fixture.requests();
          await fixture.replaceMempoolAfterScans(0, [txid]);
          final script =
              _walletScripts()['ext1'] ?? fail('Missing payment script');
          final pause = await fixture.pauseNextHistory(
            afterAnswer: true,
            scriptHash: _scripthash(script),
          );
          final staleResponse = a.execute(descriptor);
          late SyncCompletion intervening;
          late FixturePhase finalPhase;
          try {
            await pause.reached.timeout(const Duration(seconds: 5));
            finalPhase = await fixture.load(
              delta ? 'S5-incoming-older-revealed' : 'S10-no-change',
              delta ? 1 : 0,
            );
            intervening = completed(await b.execute(descriptor));
            expect(
              intervening.revision?.revision,
              basis.revision + (delta ? 1 : 0),
            );
          } finally {
            await pause.resume();
            await staleResponse;
          }
          final result = completed(await staleResponse);
          expect(result.revision?.revision, basis.revision + 1);
          expect(
            (await fixture.requests()).counts['blockchain.headers.subscribe'],
            delta ? 3 : 2,
          );
          final read = _Wallet.open(path);
          try {
            expect(_observe(read.wallet, {'T2': txid}), {
              'T2': delta ? finalPhase.truth['T2'] : 'mempool',
            });
          } finally {
            read.close();
          }
        },
      );
    }

    for (final (finalPresent, initiallyConfirmed) in [
      (true, false),
      (false, false),
      (false, true),
    ]) {
      test(
        'detached scan uses the final replacement seen between scans (present=$finalPresent, confirmed=$initiallyConfirmed)',
        () async {
          final phase = await fixture.load('S10-no-change', 0);
          final funding =
              phase.ids['T1'] ?? fail('Missing funding transaction');
          completed(await sync.execute(descriptor));
          final client = bdk.ElectrumClient(
            url: fixture.url,
            socks5: null,
            timeout: 5,
            retry: 0,
            validateDomain: false,
          );
          addTearDown(client.dispose);
          final input = (txId: funding, vout: 0);
          final first = _replacementSpend(path, input, 90000);
          final second = _replacementSpend(path, input, 89000);
          String send(Uint8List raw) {
            final tx = bdk.Transaction(transactionBytes: raw);
            try {
              final id = client.transactionBroadcast(tx: tx);
              try {
                return id.toString();
              } finally {
                id.dispose();
              }
            } finally {
              tx.dispose();
            }
          }

          await fixture.exposeBroadcasts(true);
          final original = send(first);
          if (initiallyConfirmed) {
            await fixture.confirmBroadcast(original);
            completed(await sync.execute(descriptor));
            final stored = _Wallet.open(path);
            try {
              expect(
                _observe(stored.wallet, {'original': original})['original'],
                startsWith('confirmed@'),
              );
            } finally {
              stored.close();
            }
            await fixture.reorgTip();
          } else {
            // Seed an earlier observation epoch without relying on clock
            // movement between fixture calls.
            final seeded = _Wallet.open(path);
            final originalTx = bdk.Transaction(transactionBytes: first);
            try {
              seeded.wallet.applyUnconfirmedTxs(
                unconfirmedTxs: [
                  bdk.UnconfirmedTx(tx: originalTx, lastSeen: 1),
                ],
              );
              seeded.wallet.persist(persister: seeded.persister);
            } finally {
              originalTx.dispose();
              seeded.close();
            }
          }
          await fixture.exposeBroadcasts(false);
          final replacement = send(second);
          await fixture.replaceMempoolAfterScans(0, [
            finalPresent ? original : replacement,
          ]);
          final pause = await fixture.pauseNextHistory();
          final syncing = foregroundSync(
            dir.path,
            _PausedFixtureConnection(fixture.url),
          ).execute(descriptor, discover: true);
          try {
            await pause.reached.timeout(const Duration(seconds: 5));
            await fixture.replaceMempoolAfterScans(
              0,
              finalPresent ? [replacement] : [],
            );
          } finally {
            await pause.resume();
            await syncing;
          }
          completed(await syncing);
          expect(_mempoolTimes(path, original).evicted, isNotNull);
          expect(
            _mempoolTimes(path, original).evicted,
            _mempoolTimes(path, replacement).seen,
            reason: 'The two requests use the same observation epoch',
          );
          final reopened = _Wallet.open(path);
          try {
            expect(
              _observe(reopened.wallet, {
                'original': original,
                'replacement': replacement,
              }),
              finalPresent ? {'replacement': 'mempool'} : isEmpty,
            );
          } finally {
            reopened.close();
          }
        },
      );
    }

    for (final discoverAgain in [true, false]) {
      test(
        'successive scans do not resurrect an orphaned spend (discovery=$discoverAgain)',
        () async {
          final phase = await fixture.load('S10-no-change', 0);
          final funding =
              phase.ids['T1'] ?? fail('Missing funding transaction');
          completed(await sync.execute(descriptor));
          final input = (txId: funding, vout: 0);
          final aBytes = _replacementSpend(path, input, 90000);
          final bBytes = _replacementSpend(path, input, 89000);
          final client = bdk.ElectrumClient(
            url: fixture.url,
            socks5: null,
            timeout: 5,
            retry: 0,
            validateDomain: false,
          );
          addTearDown(client.dispose);
          String send(Uint8List bytes) {
            final tx = bdk.Transaction(transactionBytes: bytes);
            try {
              final id = client.transactionBroadcast(tx: tx);
              try {
                return id.toString();
              } finally {
                id.dispose();
              }
            } finally {
              tx.dispose();
            }
          }

          final a = send(aBytes);
          await fixture.confirmBroadcast(a);
          completed(await sync.execute(descriptor));
          final ids = {'A': a, 'B': send(bBytes)};
          final confirmed = _Wallet.open(path);
          try {
            expect(
              _observe(confirmed.wallet, ids)['A'],
              startsWith('confirmed@'),
            );
          } finally {
            confirmed.close();
          }
          await fixture.reorgTip();
          await fixture.replaceMempoolAfterScans(0, [
            ids['B'] ?? fail('Missing B'),
          ]);
          await fixture.requests();
          completed(await sync.execute(descriptor, discover: true));
          expect(
            (await fixture.requests()).counts['blockchain.headers.subscribe'],
            2,
          );
          final replaced = _Wallet.open(path);
          try {
            expect(_observe(replaced.wallet, ids), {'B': 'mempool'});
          } finally {
            replaced.close();
          }
          await fixture.replaceMempoolAfterScans(0, []);
          final result = completed(
            await sync.execute(
              descriptor,
              discover: discoverAgain,
              collectIncoming: true,
            ),
          );
          expect(
            result.mode,
            discoverAgain ? SyncMode.discovery : SyncMode.revealedScripts,
          );
          expect(
            (await fixture.requests()).counts['blockchain.headers.subscribe'],
            discoverAgain ? 2 : 1,
          );
          final reopened = _Wallet.open(path);
          try {
            final unspent = reopened.wallet.listUnspent();
            expect(
              [
                _observe(reopened.wallet, ids),
                unspent
                    .map(
                      (coin) =>
                          (coin.outpoint.txid.toString(), coin.outpoint.vout),
                    )
                    .toList(),
                reopened.wallet.balance().total.toSat(),
                result.incomingTxids,
              ],
              [
                <String, String>{},
                [(funding, 0)],
                100000,
                {funding},
              ],
            );
          } finally {
            reopened.close();
          }
        },
      );
    }

    test(
      'a detached discovery cannot settle an anchor lost between scans',
      () async {
        final phase = await fixture.load('S10-no-change', 0);
        final funding = phase.ids['T1'] ?? fail('Missing funding');
        completed(await sync.execute(descriptor));
        final revisions = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        final gate = BitcoinSpendGate(
          documentsDirectory: dir.path,
          revisions: revisions,
          catalog: SingleWalletCatalog(descriptor),
        );
        final client = bdk.ElectrumClient(
          url: fixture.url,
          socks5: null,
          timeout: 5,
          retry: 0,
          validateDomain: false,
        );
        addTearDown(client.dispose);
        final input = (txId: funding, vout: 0);
        final spend = bdk.Transaction(
          transactionBytes: _replacementSpend(path, input, 99000),
        );
        addTearDown(spend.dispose);
        final id = client.transactionBroadcast(tx: spend);
        addTearDown(id.dispose);
        final txid = id.toString();
        final admission = await gate.acquire(descriptor.key);
        expect(admission, isA<BitcoinSpendAdmission>());
        final lease = admission as BitcoinSpendAdmission;
        try {
          expect(lease.accepted(txid, inputs: [input]).durable, isTrue);
        } finally {
          lease.close();
        }
        final installed = _Wallet.open(path);
        final seen =
            DateTime.now()
                .add(const Duration(days: 1))
                .millisecondsSinceEpoch ~/
            1000;
        try {
          installed.wallet.applyUnconfirmedTxs(
            unconfirmedTxs: [bdk.UnconfirmedTx(tx: spend, lastSeen: seen)],
          );
          installed.wallet.persist(persister: installed.persister);
        } finally {
          installed.close();
        }
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
        await fixture.confirmBroadcast(txid);
        await fixture.reorgTipAfterScans(1);
        await fixture.requests();
        completed(await sync.execute(descriptor, discover: true));
        final requests = await fixture.requests();
        expect(requests.counts['blockchain.headers.subscribe'], 2);
        expect(
          requests.counts['blockchain.transaction.get_merkle'],
          greaterThanOrEqualTo(1),
        );
        final times = _mempoolTimes(path, txid);
        expect(times.seen, seen);
        // The absence check runs at the pass start, which is older than this
        // sighting: the eviction is recorded but cannot unseat the transaction.
        expect(times.evicted, lessThan(seen));
        final read = _Wallet.open(path);
        try {
          // The stale anchor left by the reorg keeps the transaction canonical,
          // but no block of the final chain confirms it.
          expect(_observe(read.wallet, {'A': txid}), {'A': 'mempool'});
          // Canonicality is not fresh evidence. The final REVEALED response
          // neither confirmed the spend nor listed it in its mempool, so this
          // pass observed nothing and must not release the spend gate.
          expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
        } finally {
          read.close();
        }
      },
    );

    test('an anchor on a replaced block does not observe a spend', () async {
      final phase = await fixture.load('S10-no-change', 0);
      final funding = phase.ids['T1'] ?? fail('Missing funding');
      completed(await sync.execute(descriptor));
      final revisions = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      addTearDown(revisions.close);
      final gate = BitcoinSpendGate(
        documentsDirectory: dir.path,
        revisions: revisions,
        catalog: SingleWalletCatalog(descriptor),
      );
      final client = bdk.ElectrumClient(
        url: fixture.url,
        socks5: null,
        timeout: 5,
        retry: 0,
        validateDomain: false,
      );
      addTearDown(client.dispose);
      final input = (txId: funding, vout: 0);
      final receive = _walletScripts()['ext0'] ?? fail('Missing script');
      final spend = bdk.Transaction(
        transactionBytes: _replacementSpend(
          path,
          input,
          99000,
          scriptHex: receive,
        ),
      );
      addTearDown(spend.dispose);
      final id = client.transactionBroadcast(tx: spend);
      addTearDown(id.dispose);
      final txid = id.toString();
      final admission = await gate.acquire(descriptor.key);
      expect(admission, isA<BitcoinSpendAdmission>());
      final lease = admission as BitcoinSpendAdmission;
      try {
        expect(lease.accepted(txid, inputs: [input]).durable, isTrue);
      } finally {
        lease.close();
      }
      // Nothing has observed the spend yet: the gate blocks.
      expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);

      // The server mines the spend, then serves a replaced block at the tip:
      // that block's header and the spend's merkle proof still validate, but
      // the header chain the wallet follows no longer carries the block.
      await fixture.confirmBroadcast(txid);
      await fixture.staleTipConfirmation();
      await fixture.requests();
      // The response itself calls this spend anchored and never unconfirmed.
      final reference = _Wallet.open(path);
      try {
        final builder = reference.wallet.startSyncWithRevealedSpks();
        final request = builder.build();
        try {
          final update = BdkElectrumDatasource(client)
              .syncRequest(request, fetchPrevTxouts: true, batchSize: 50);
          try {
            final observations = update.transactionObservations();
            expect(observations.unconfirmed, isNot(contains(txid)));
            expect(observations.anchored, contains(txid));
          } finally {
            update.dispose();
          }
        } finally {
          request.dispose();
          builder.dispose();
        }
      } finally {
        reference.close();
      }
      completed(await sync.execute(descriptor));
      final requests = await fixture.requests();
      expect(
        requests.counts['blockchain.transaction.get_merkle'],
        greaterThanOrEqualTo(1),
      );
      final read = _Wallet.open(path);
      try {
        // The off-chain anchor leaves the spend canonical but unconfirmed:
        // nothing in the wallet's chain confirms it, and it is not listed in
        // the response's mempool either.
        expect(_observe(read.wallet, {'A': txid}), {'A': 'mempool'});
      } finally {
        read.close();
      }
      // The response only called this spend anchored, on a block the chain
      // does not hold. That is not an observation of an unconfirmed spend,
      // so it must not release the gate.
      expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);

      // The next pass finds the spend in a block the chain does hold, and
      // only that confirmation observes it.
      await fixture.confirmBroadcast(txid);
      completed(await sync.execute(descriptor));
      expect(await gate.check(descriptor.key), BitcoinSpendStatus.ready);
    });

    test('a listing never observes a spend whose body was rejected', () async {
      final phase = await fixture.load('S10-no-change', 0);
      final funding = phase.ids['T1'] ?? fail('Missing funding');
      completed(await sync.execute(descriptor));
      final revisions = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      addTearDown(revisions.close);
      final gate = BitcoinSpendGate(
        documentsDirectory: dir.path,
        revisions: revisions,
        catalog: SingleWalletCatalog(descriptor),
      );
      final client = bdk.ElectrumClient(
        url: fixture.url,
        socks5: null,
        timeout: 5,
        retry: 0,
        validateDomain: false,
      );
      addTearDown(client.dispose);
      final input = (txId: funding, vout: 0);
      final receive = _walletScripts()['ext0'] ?? fail('Missing script');
      final raw = _replacementSpend(path, input, 99000, scriptHex: receive);
      final spend = bdk.Transaction(transactionBytes: raw);
      addTearDown(spend.dispose);
      final id = client.transactionBroadcast(tx: spend);
      addTearDown(id.dispose);
      final txid = id.toString();
      final admission = await gate.acquire(descriptor.key);
      expect(admission, isA<BitcoinSpendAdmission>());
      final lease = admission as BitcoinSpendAdmission;
      try {
        expect(lease.accepted(txid, inputs: [input]).durable, isTrue);
      } finally {
        lease.close();
      }
      // The spend reaches the wallet as an unconfirmed transaction of its
      // own graph, without any pass having observed it yet: the gate blocks.
      expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
      final installed = _Wallet.open(path);
      try {
        installed.wallet.applyUnconfirmedTxs(
          unconfirmedTxs: [bdk.UnconfirmedTx(tx: spend, lastSeen: 1)],
        );
        installed.wallet.persist(persister: installed.persister);
        expect(_observe(installed.wallet, {'A': txid}), {'A': 'mempool'});
      } finally {
        installed.close();
      }
      await fixture.exposeBroadcasts(true);

      // The server keeps listing the spend as unconfirmed but serves a body
      // whose witness does not verify. A transaction id does not commit to
      // its witness, so the server is still answering for the same spend.
      await fixture.replaceTxBody(txid, _hex(_invalidWitnessCopy(raw)));

      // Native behaviour on a detached copy of the same wallet: the response
      // marks the spend unconfirmed, and applying it rejects the copy the
      // server served while the wallet keeps the valid one it already held.
      await fixture.requests();
      final reference = _Wallet.open(path);
      try {
        final builder = reference.wallet.startSyncWithRevealedSpks();
        final request = builder.build();
        try {
          final update = BdkElectrumDatasource(client)
              .syncRequest(request, fetchPrevTxouts: true, batchSize: 50);
          try {
            expect(
              update.transactionObservations().unconfirmed,
              contains(txid),
            );
            final events = reference.wallet.applyUpdateEvents(update: update);
            try {
              final rejected = events.whereType<bdk.TxRejectedWalletEvent>();
              expect(rejected.map((event) => event.txid.toString()), [txid]);
              expect(rejected.map((event) => event.reason), [
                isA<bdk.InvalidInputTxRejectedReason>(),
              ]);
              expect(_observe(reference.wallet, {'A': txid}), {'A': 'mempool'});
            } finally {
              _disposeWalletEvents(events);
            }
          } finally {
            update.dispose();
          }
        } finally {
          request.dispose();
          builder.dispose();
        }
      } finally {
        reference.close();
      }

      // The same response reaches the production pass. Its prefill sidecar
      // is optional: with it, the client answers a known txid from the
      // wallet's own body and the server's rejected variant never reaches
      // the update. Block it so this pass takes the documented no-prefill
      // path and applies the body the server serves.
      for (final suffix in const ['', '-journal', '-wal', '-shm']) {
        final file = File('$path.parents.sqlite$suffix');
        if (file.existsSync()) file.deleteSync();
      }
      Directory('$path.parents.sqlite').createSync();
      await fixture.requests();
      completed(await sync.execute(descriptor));
      expect((await fixture.requests()).fetchedTxids, contains(txid));
      final read = _Wallet.open(path);
      try {
        // The invalid copy was refused; the wallet still holds the spend it
        // already had, unconfirmed.
        expect(_observe(read.wallet, {'A': txid}), {'A': 'mempool'});
      } finally {
        read.close();
      }
      // The server listed the spend, but the only body it served for it was
      // invalid and the native layer refused it. That listing is not an
      // observation, so it must not release the gate.
      expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
    });

    test('a rejection only the full scan saw does not protect the absences of '
        'the final response', () async {
      final phase = await fixture.load('S10-no-change', 0);
      final funding = phase.ids['T1'] ?? fail('Missing funding');
      final invalid = phase.ids['T5'] ?? fail('Missing invalid fixture spend');
      completed(await sync.execute(descriptor));
      final client = bdk.ElectrumClient(
        url: fixture.url,
        socks5: null,
        timeout: 5,
        retry: 0,
        validateDomain: false,
      );
      addTearDown(client.dispose);
      final input = (txId: funding, vout: 0);
      // Two fee-exact spends of the same coin, so neither leaves the wallet
      // change: only the coin itself can come back as unspent.
      final spends = <String>[];
      for (final script in ['0014${'ab' * 20}', '0014${'cd' * 20}']) {
        final tx = bdk.Transaction(
          transactionBytes: _replacementSpend(
            path,
            input,
            99000,
            scriptHex: script,
          ),
        );
        try {
          final id = client.transactionBroadcast(tx: tx);
          try {
            spends.add(id.toString());
          } finally {
            id.dispose();
          }
        } finally {
          tx.dispose();
        }
      }
      // Both conflicting spends are listed: the wallet adopts one of them as
      // an unconfirmed spend of its only coin.
      await fixture.exposeBroadcasts(true);
      completed(await sync.execute(descriptor));
      final before = _Wallet.open(path);
      try {
        expect(_canonicalAmong(before.wallet, spends.toSet()), isNotEmpty);
        expect(before.wallet.listUnspent(), isEmpty);
      } finally {
        before.close();
      }

      // The discovery pass's full scan also meets the invalid conflict of
      // the same outpoint, which the native layer rejects. The server then
      // forgets all three spends before the revealed follow-up, so that
      // response carries none of them.
      await fixture.requests();
      await fixture.replaceMempoolAfterScans(0, [...spends, invalid]);
      await fixture.forgetAfterTips(2, [...spends, invalid]);
      completed(await sync.execute(descriptor, discover: true));
      expect(
        (await fixture.requests()).counts['blockchain.headers.subscribe'],
        2,
      );
      final after = _Wallet.open(path);
      try {
        // The rejection belongs to the full scan's view, which the revealed
        // response did not repeat: it is not an absence the final response
        // protected. Neither spend may survive, and the coin is free again.
        expect(_canonicalAmong(after.wallet, spends.toSet()), isEmpty);
        expect(
          [
            for (final coin in after.wallet.listUnspent())
              '${coin.outpoint.txid}:${coin.outpoint.vout}',
          ],
          ['$funding:0'],
        );
      } finally {
        after.close();
      }
    });

    test(
      'discovery preserves native rejection of an invalid conflict',
      () async {
        final phase = await fixture.load('S10-no-change', 0);
        final funding = phase.ids['T1'] ?? fail('Missing funding');
        final forged = phase.ids['T5'] ?? fail('Missing invalid fixture spend');
        completed(await sync.execute(descriptor));
        final client = bdk.ElectrumClient(
          url: fixture.url,
          socks5: null,
          timeout: 5,
          retry: 0,
          validateDomain: false,
        );
        addTearDown(client.dispose);
        final raw = _replacementSpend(path, (txId: funding, vout: 0), 99000);
        final spend = bdk.Transaction(transactionBytes: raw);
        addTearDown(spend.dispose);
        final id = client.transactionBroadcast(tx: spend);
        addTearDown(id.dispose);
        final original = id.toString();
        final installed = _Wallet.open(path);
        try {
          installed.wallet.applyUnconfirmedTxs(
            unconfirmedTxs: [bdk.UnconfirmedTx(tx: spend, lastSeen: 1)],
          );
          installed.wallet.persist(persister: installed.persister);
          expect(_observe(installed.wallet, {'A': original}), {'A': 'mempool'});
        } finally {
          installed.close();
        }
        final ids = {'A': original, 'forged': forged};
        final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        // The discovery pass runs after the server's mempool change, so its
        // full scan already carries the forged conflict.
        await fixture.replaceMempoolAfterScans(0, [forged]);
        final reference = _Wallet.open(path);
        bdk.Update? fullUpdate;
        try {
          // Production applies both requests of a discovery pass to one staged
          // graph: replay the same FULL update here before the REVEALED one.
          final full = reference.wallet.startFullScanAt(startTime: timestamp);
          final fullRequest = full.build();
          try {
            fullUpdate = BdkElectrumDatasource(client)
                .fullScanRequest(fullRequest, stopGap: 20, batchSize: 50);
            final events = reference.wallet.applyUpdateEvents(
              update: fullUpdate,
            );
            try {
              final rejected = events.whereType<bdk.TxRejectedWalletEvent>();
              expect(
                rejected.map((event) => event.txid.toString()),
                contains(forged),
              );
              expect(
                rejected.map((event) => event.reason),
                contains(isA<bdk.InvalidInputTxRejectedReason>()),
              );
              // The forged spend is rejected, so the spend it conflicts with
              // stays canonical and keeps the wallet's only coin unavailable.
              expect(_observe(reference.wallet, ids), {'A': 'mempool'});
              expect(reference.wallet.listUnspent(), isEmpty);
            } finally {
              _disposeWalletEvents(events);
            }
          } finally {
            fullRequest.dispose();
            full.dispose();
          }
          final requestBuilder = reference.wallet.startSyncWithRevealedSpks();
          final request = requestBuilder.build();
          try {
            final update = BdkElectrumDatasource(client)
                .syncRequest(request, fetchPrevTxouts: true, batchSize: 50);
            try {
              expect(update.transactionObservations().listed, contains(forged));
              expect(
                update.transactionObservations().listed,
                isNot(contains(original)),
              );
              final events = reference.wallet.applyUpdateEvents(update: update);
              try {
                final rejected = events.whereType<bdk.TxRejectedWalletEvent>();
                expect(
                  rejected.map((event) => event.txid.toString()),
                  contains(forged),
                );
                expect(
                  rejected.map((event) => event.reason),
                  contains(isA<bdk.InvalidInputTxRejectedReason>()),
                );
                // The forged conflict is rejected again, so the spend it
                // conflicts with stays canonical and keeps spending the
                // funded outpoint.
                expect(_observe(reference.wallet, ids), {'A': 'mempool'});
                expect(_walletInputs(reference.wallet, original), {
                  '$funding:0',
                });
                expect(reference.wallet.listUnspent(), isEmpty);
              } finally {
                _disposeWalletEvents(events);
              }
            } finally {
              update.dispose();
            }
          } finally {
            request.dispose();
            requestBuilder.dispose();
          }
        } finally {
          reference.close();
          fullUpdate?.dispose();
        }
        await fixture.requests();
        completed(await sync.execute(descriptor, discover: true));
        expect(
          (await fixture.requests()).counts['blockchain.headers.subscribe'],
          2,
        );
        final persisted = _Wallet.open(path);
        try {
          expect(
            [
              _observe(persisted.wallet, ids),
              persisted.wallet.listUnspent().length,
            ],
            [
              {'A': 'mempool'},
              0,
            ],
          );
        } finally {
          persisted.close();
        }
      },
    );

    test(
      'discovery preserves a cached outgoing spend listed by its prevout',
      () async {
        final phase = await fixture.load('S10-no-change', 0);
        final funding = phase.ids['T1'] ?? fail('Missing funding');
        completed(await sync.execute(descriptor));
        final spend = bdk.Transaction(
          transactionBytes: _replacementSpend(path, (
            txId: funding,
            vout: 0,
          ), 99000),
        );
        addTearDown(spend.dispose);
        final client = bdk.ElectrumClient(
          url: fixture.url,
          socks5: null,
          timeout: 5,
          retry: 0,
          validateDomain: false,
        );
        addTearDown(client.dispose);
        final outputs = spend.output();
        try {
          expect(
            outputs,
            hasLength(1),
            reason: 'The spend has no change output',
          );
        } finally {
          for (final output in outputs) {
            output.scriptPubkey.dispose();
            output.value.dispose();
          }
        }
        await fixture.exposeBroadcasts(true);
        final txid = client.transactionBroadcast(tx: spend);
        addTearDown(txid.dispose);
        final id = txid.toString();
        completed(await sync.execute(descriptor));
        await fixture.requests();
        completed(await sync.execute(descriptor, discover: true));
        final requests = await fixture.requests();
        expect(requests.counts['blockchain.headers.subscribe'], 2);
        expect(requests.fetchedTxids, isNot(contains(id)));
        expect(_mempoolTimes(path, id).evicted, isNull);
        final otherScript = _walletScripts()['ext1'] ?? fail('Missing script');
        await fixture.hideFromHistory(id);
        final targeted = completed(
          await sync.execute(
            descriptor,
            targets: [
              SyncTransactionTarget(
                txid: phase.ids['T2'] ?? fail('Missing target'),
                outputScripts: [Uint8List.fromList(_bytes(otherScript))],
              ),
            ],
          ),
        );
        expect(targeted.mode, SyncMode.targeted);
        expect(_mempoolTimes(path, id).evicted, isNull);
        await fixture.load('S10-no-change', 0);
        // Loading the chain fixture clears broadcasts; re-announce the
        // transaction before the ordinary one-request sync.
        await fixture.exposeBroadcasts(true);
        client.transactionBroadcast(tx: spend).dispose();
        expect(
          completed(await sync.execute(descriptor)).mode,
          SyncMode.revealedScripts,
        );
        expect(_mempoolTimes(path, id).evicted, isNull);
        final read = _Wallet.open(path);
        try {
          expect(_observe(read.wallet, {'spend': id}), {'spend': 'mempool'});
        } finally {
          read.close();
        }
      },
    );

    test(
      'discovery terminates when a saved sighting is newer than an eviction',
      () async {
        final phase = await fixture.load('S9-mempool-then-confirmed', 0);
        final txid = phase.ids['T2'] ?? fail('Missing mempool payment');
        final confirmed = phase.ids['T1'] ?? fail('Missing confirmed payment');
        completed(await sync.execute(descriptor));
        final store = _Wallet.open(path);
        final id = bdk.Txid.fromString(hex: txid);
        final newer =
            DateTime.now()
                .add(const Duration(days: 1))
                .millisecondsSinceEpoch ~/
            1000;
        try {
          final tx =
              store.wallet.getTx(txid: id)?.transaction ??
              fail('Missing wallet transaction');
          try {
            store.wallet.applyUnconfirmedTxs(
              unconfirmedTxs: [bdk.UnconfirmedTx(tx: tx, lastSeen: newer)],
            );
            store.wallet.persist(persister: store.persister);
          } finally {
            tx.dispose();
          }
        } finally {
          id.dispose();
          store.close();
        }
        await fixture.hideFromHistory(txid);
        await fixture.hideFromHistory(confirmed);
        completed(
          await sync
              .execute(descriptor, discover: true)
              .timeout(const Duration(seconds: 8)),
        );
        final times = _mempoolTimes(path, txid);
        expect(times.seen, newer);
        expect(times.evicted, lessThan(newer));
        final read = _Wallet.open(path);
        try {
          expect(_observe(read.wallet, phase.ids), phase.truth);
        } finally {
          read.close();
        }
      },
    );

    test(
      'same receive during fetch preserves the stamp and skips refetch',
      () async {
        File(path).deleteSync();
        _Wallet.open(path).close();
        final server = await ElectrumFixture.start({
          for (final name in _walletScripts().keys) name: '0014${'cd' * 20}',
        });
        addTearDown(server.close);
        await server.load('S10-no-change', 0);
        final scanning = foregroundSync(
          dir.path,
          _PausedFixtureConnection(server.url),
        );
        final before =
            completed(await scanning.execute(descriptor)).revision ??
            fail('Missing revision');
        final revisions = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        final reader = SqliteWalletRevisionReader(revisions);
        addTearDown(reader.close);
        final writer = NativeWalletWriterRepository(
          revisions: revisions,
          reader: reader,
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
        );
        final initial = await writer.receive(
          descriptor.key,
          expectedGeneration: before.generation,
        );
        final issued = switch (initial) {
          Ok(:final value) => value,
          Err(:final failure) => fail('Unexpected ${failure.runtimeType}'),
        };
        final nativeBefore = File(path).readAsBytesSync();
        final db = sqlite3.open(revisionStorePath(dir.path));
        addTearDown(db.close);
        Map<String, Object?> row() =>
            Map.of(db.select('SELECT * FROM revisions').single);
        final rowBefore = row();
        var pending = 0;
        revisions.onPendingWrite = (_) => pending++;
        await server.requests();
        final pause = await server.pauseNextHistory();
        final syncing = scanning.execute(descriptor);
        try {
          await pause.reached.timeout(const Duration(seconds: 5));
          final received = await writer.receive(
            descriptor.key,
            expectedGeneration: before.generation,
          );
          expect(
            received,
            isA<Ok<ReceiveAddressIssued, SyncFailure>>().having(
              (result) => (
                result.value.index,
                result.value.address,
                result.value.revision,
              ),
              'unchanged address and stamp',
              (issued.index, issued.address, issued.revision),
            ),
          );
          expect(pending, 1);
          expect(row(), rowBefore);
          expect(File(path).readAsBytesSync(), nativeBefore);
        } finally {
          await pause.resume();
          await syncing;
        }
        expect(completed(await syncing).revision, issued.revision);
        final requests = await server.requests();
        expect(requests.counts['blockchain.headers.subscribe'], 1);
        expect(requests.counts['blockchain.scripthash.get_history'], 1);
      },
    );

    test('receive still commits for used, reserved, advanced and reconciled indices', () async {
      await fixture.load('S6-incoming-last-revealed', 1);
      final baseline =
          completed(await sync.execute(descriptor)).revision ??
          fail('Missing baseline');
      final revisions = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      addTearDown(revisions.close);
      final reader = SqliteWalletRevisionReader(revisions);
      addTearDown(reader.close);
      final reserved = _ReservedAddresses();
      final writer = NativeWalletWriterRepository(
        revisions: revisions,
        reader: reader,
        documentsDirectory: dir.path,
        catalog: SingleWalletCatalog(descriptor),
        reservedAddresses: reserved,
      );
      Future<WalletRevision> receive(
        WalletRevision previous,
        int index, {
        bool advance = false,
      }) async {
        final result = await writer.receive(
          descriptor.key,
          expectedGeneration: previous.generation,
          advance: advance,
        );
        final issued = switch (result) {
          Ok(:final value) => value,
          Err(:final failure) => fail('Unexpected ${failure.runtimeType}'),
        };
        expect(issued.index, index);
        expect(issued.revision.revision, greaterThan(previous.revision));
        expect(revisions.record(descriptor.key)?.issued, index);
        expect(revisions.record(descriptor.key)?.candidate, isNull);
        return issued.revision;
      }

      final afterUsed = await receive(baseline, 3);
      final native = _Wallet.open(path);
      final third = native.wallet.peekAddress(
        keychain: bdk.KeychainKind.external_,
        index: 3,
      );
      reserved.addresses.add(third.address.toString());
      third.address.dispose();
      native.close();
      final afterReserved = await receive(afterUsed, 4);
      final afterAdvance = await receive(afterReserved, 5, advance: true);
      final advanced = _Wallet.open(path);
      for (final result in advanced.wallet.revealAddressesTo(
        keychain: bdk.KeychainKind.external_,
        index: 7,
      )) {
        result.address.dispose();
      }
      advanced.wallet.persist(persister: advanced.persister);
      advanced.close();
      final afterNativeChange = await receive(afterAdvance, 7);

      revisions.begin(descriptor.key, WriteIntent.receive);
      revisions.reserveReceive(descriptor.key, 8);
      final afterRecovery = await receive(afterNativeChange, 8);
      expect(revisions.record(descriptor.key)?.intent, isNull);
      revisions.begin(descriptor.key, WriteIntent.sync);
      revisions.finish(descriptor.key, needsSync: true);
      expect(
        await writer.receive(
          descriptor.key,
          expectedGeneration: afterRecovery.generation,
        ),
        isA<Err<ReceiveAddressIssued, SyncFailure>>().having(
          (result) => result.failure,
          'needs sync',
          isA<SyncNeedsRepairFailure>(),
        ),
      );
    });

    test(
      'receive commits during paused Electrum fetch and refetch covers it',
      () async {
        sync = foregroundSync(dir.path, _PausedFixtureConnection(fixture.url));
        await fixture.load('S7-incoming-unrevealed-in-gap', 0);
        final initial = completed(await sync.execute(descriptor));
        final generation =
            initial.revision?.generation ?? fail('no generation');
        final revisions = RevisionStoreDatasource.openForeground(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        final reader = SqliteWalletRevisionReader(revisions);
        addTearDown(reader.close);
        final writer = NativeWalletWriterRepository(
          revisions: revisions,
          reader: reader,
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
        );
        Future<Result<ReceiveAddressIssued, SyncFailure>> receive() =>
            writer.receive(
              descriptor.key,
              expectedGeneration: generation,
              advance: true,
            );
        for (final index in [3, 4]) {
          expect(
            await receive(),
            isA<Ok<ReceiveAddressIssued, SyncFailure>>().having(
              (result) => result.value.index,
              'index',
              index,
            ),
          );
        }
        final before = revisions.record(descriptor.key)?.state.stamp;
        final phase = await fixture.load('S7-incoming-unrevealed-in-gap', 1);
        await fixture.requests();
        final pause = await fixture.pauseNextHistory();
        var finished = false;
        final syncWatch = Stopwatch()..start();
        final syncing = sync
            .execute(descriptor)
            .whenComplete(() => finished = true);
        final Result<ReceiveAddressIssued, SyncFailure> received;
        RevisionRecord? during;
        final bool stillFetching;
        final Duration receiveLatency;
        try {
          await pause.reached.timeout(const Duration(seconds: 5));
          during = revisions.record(descriptor.key);
          final receiveWatch = Stopwatch()..start();
          received = await receive();
          receiveLatency = receiveWatch.elapsed;
          stillFetching = !finished;
        } finally {
          await pause.resume();
        }
        final result = await syncing;
        final receiveOutcome = switch (received) {
          Ok() => 'issued',
          Err(:final failure) => failure.logCode,
        };
        print(
          'Paused BDK fetch: receive ${receiveLatency.inMicroseconds} µs '
          '($receiveOutcome), sync ${syncWatch.elapsedMicroseconds} µs',
        );
        expect(
          received,
          isA<Ok<ReceiveAddressIssued, SyncFailure>>().having(
            (result) => result.value.index,
            'index',
            5,
          ),
        );
        expect(during?.state.lifecycle, WalletLifecycle.active);
        expect(during?.state.stamp, before);
        expect(during?.intent, isNull);
        expect(stillFetching, isTrue);
        expect(receiveLatency, lessThan(const Duration(seconds: 1)));
        expect(receiveLatency, lessThan(syncWatch.elapsed));
        final completion = completed(result);
        expect(completion.mode, SyncMode.revealedScripts);
        final reopened = _Wallet.open(path);
        try {
          expect(
            reopened.wallet.derivationIndex(
              keychain: bdk.KeychainKind.external_,
            ),
            5,
          );
          expect(_observe(reopened.wallet, phase.ids), phase.truth);
        } finally {
          reopened.close();
        }
        final requests = await fixture.requests();
        // First request covered 5 external and 1 internal scripts; the refetch
        // covers all of them plus the newly issued external script.
        expect(requests.counts['blockchain.scripthash.get_history'], 13);
      },
    );

    test('two stale detached bases consume only one refetch', () async {
      await fixture.load('S10-no-change', 0);
      final before =
          completed(await sync.execute(descriptor)).revision ??
          fail('Missing baseline revision');
      final revisions = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      addTearDown(revisions.close);
      final reader = SqliteWalletRevisionReader(revisions);
      addTearDown(reader.close);
      final writer = NativeWalletWriterRepository(
        revisions: revisions,
        reader: reader,
        documentsDirectory: dir.path,
        catalog: SingleWalletCatalog(descriptor),
        reservedAddresses: NoReservedAddresses(),
      );
      await fixture.advanceTip();
      await fixture.requests();
      var pause = await fixture.pauseNextHistory();
      final syncing = foregroundSync(
        dir.path,
        _PausedFixtureConnection(fixture.url),
      ).execute(descriptor);
      try {
        for (var attempt = 0; attempt < 2; attempt++) {
          await pause.reached.timeout(const Duration(seconds: 5));
          expect(
            await writer.receive(
              descriptor.key,
              expectedGeneration: before.generation,
              advance: true,
            ),
            isA<Ok<ReceiveAddressIssued, SyncFailure>>(),
          );
          if (attempt == 0) {
            pause = await fixture.pauseNextHistory(resumePrevious: true);
          }
        }
      } finally {
        await pause.resume();
        await syncing;
      }
      expect(
        await syncing,
        isA<Err<SyncCompletion, SyncFailure>>().having(
          (result) => result.failure,
          'failure',
          isA<SyncBusyFailure>(),
        ),
      );
      expect(
        (await fixture.requests()).counts['blockchain.headers.subscribe'],
        2,
      );
      final record = revisions.record(descriptor.key);
      expect(record?.state.stamp.revision, before.revision + 2);
      expect(record?.intent, isNull);
      expect(record?.state.syncFailed, isFalse);
    });

    test('a failed detached fetch keeps its connection failure when receive moves the basis', () async {
      await fixture.load('S10-no-change', 0);
      final before =
          completed(await sync.execute(descriptor)).revision ??
          fail('Missing baseline revision');
      final revisions = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      addTearDown(revisions.close);
      final reader = SqliteWalletRevisionReader(revisions);
      addTearDown(reader.close);
      final writer = NativeWalletWriterRepository(
        revisions: revisions,
        reader: reader,
        documentsDirectory: dir.path,
        catalog: SingleWalletCatalog(descriptor),
        reservedAddresses: NoReservedAddresses(),
      );
      await fixture.advanceTip();
      await fixture.requests();
      final pause = await fixture.pauseNextHistory();
      final syncing = foregroundSync(
        dir.path,
        _PausedFixtureConnection(fixture.url),
      ).execute(descriptor);
      late Uint8List receivedStore;
      try {
        await pause.reached.timeout(const Duration(seconds: 5));
        expect(
          await writer.receive(
            descriptor.key,
            expectedGeneration: before.generation,
            advance: true,
          ),
          isA<Ok<ReceiveAddressIssued, SyncFailure>>(),
        );
        receivedStore = File(path).readAsBytesSync();
        await fixture.failHistoriesAfter(0);
      } finally {
        await pause.resume();
      }
      try {
        final result = await syncing;
        final record = revisions.record(descriptor.key);
        expect(record?.state.stamp.revision, before.revision + 1);
        expect(record?.state.syncFailed, isFalse);
        expect(record?.intent, isNull);
        expect(File(path).readAsBytesSync(), receivedStore);
        expect(
          (await fixture.requests()).counts['blockchain.headers.subscribe'],
          1,
        );
        expect(
          result,
          isA<Err<SyncCompletion, SyncFailure>>().having(
            (failure) => failure.failure,
            'failure',
            isA<SyncConnectionFailure>(),
          ),
        );
      } finally {
        await fixture.failHistoriesAfter(null);
      }
    });

    test(
      'failed post-preparation revision read closes the detached sidecar',
      () async {
        await fixture.load('S10-no-change', 0);
        completed(await sync.execute(descriptor));
        final cachePath = ElectrumCacheDatasource.pathFor(path);
        expect(_walletFileHandles(cachePath), isEmpty);
        final blocker = sqlite3.open(cachePath);
        blocker.execute('BEGIN EXCLUSIVE');
        final baseline = _walletFileHandles(cachePath).length;
        final metadata = sqlite3.open(revisionStorePath(dir.path));
        addTearDown(metadata.close);
        await fixture.requests();
        final syncing = sync.execute(descriptor);
        var renamed = false;
        try {
          // The waiting sidecar connection proves the worker has already
          // passed all admission reads and is inside native preparation.
          final watch = Stopwatch()..start();
          while (_walletFileHandles(cachePath).length <= baseline) {
            if (watch.elapsed >= const Duration(seconds: 3)) {
              fail('Worker did not open the blocked sidecar');
            }
            await Future<void>.delayed(const Duration(milliseconds: 2));
          }
          metadata.execute(
            'ALTER TABLE revisions RENAME TO withheld_revisions',
          );
          renamed = true;
        } finally {
          blocker.execute('ROLLBACK');
          blocker.close();
        }

        final lockPath = switch (writerLockPath(dir.path, descriptor.key)) {
          Ok(:final value) => value,
          Err() => fail('Missing writer lease path'),
        };
        // Hold the acknowledgement on this isolate and wait for the worker
        // to release its lease. Allow the finally block to run before counting
        // descriptors, without giving isolate shutdown a chance to sweep them.
        final finishing = Stopwatch()..start();
        while (_openWalletFiles(lockPath).isNotEmpty) {
          if (finishing.elapsed >= const Duration(seconds: 2)) {
            fail('Worker did not release its preparation lease');
          }
          sleep(const Duration(milliseconds: 2));
        }
        sleep(const Duration(milliseconds: 30));
        final sidecarHandles = _walletFileHandles(cachePath).length;
        try {
          expect(
            await syncing,
            isA<Err<SyncCompletion, SyncFailure>>().having(
              (failure) => failure.failure,
              'failure',
              isA<SyncStorageFailure>(),
            ),
          );
          expect(
            (await fixture.requests()).counts['blockchain.headers.subscribe'],
            isNull,
          );
          expect(_openWalletFiles(path), isEmpty);
          expect(
            sidecarHandles,
            0,
            reason:
                'The worker still owns a sidecar handle before isolate exit.',
          );
        } finally {
          if (renamed) {
            metadata.execute(
              'ALTER TABLE withheld_revisions RENAME TO revisions',
            );
          }
        }
      },
      skip: Platform.isLinux ? false : 'Requires /proc/self/fd',
    );

    test(
      'a same-revision broadcast during fetch forces fresh spend evidence',
      () async {
        sync = foregroundSync(dir.path, _PausedFixtureConnection(fixture.url));
        final phase = await fixture.load('S1-reorg-reconfirmed', 0);
        final initial = completed(await sync.execute(descriptor));
        final before = initial.revision ?? fail('missing revision');
        final input = (txId: phase.ids['T1'] ?? fail('missing T1'), vout: 0);
        final signed = SignedBitcoinTransaction(
          _replacementSpend(path, input, 5000),
        );
        final stores = openForeground(
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
          freezes: MemoryFreezeStore(),
          inputReservations: _NoInputReservations(),
          connections: connections,
        );
        addTearDown(stores.close);
        final revisions = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        await fixture.requests();
        final pause = await fixture.pauseNextHistory();
        final syncing = sync.execute(descriptor);
        String? txid;
        WalletRevision? afterBroadcast;
        BitcoinSpendStatus? afterAcceptance;
        try {
          await pause.reached.timeout(const Duration(seconds: 5));
          final receipt = await stores.spend.broadcast(
            signedForGeneration(
              key: descriptor.key,
              generation: before.generation,
              transaction: signed,
            ),
          );
          txid = switch (receipt) {
            Ok(:final value) => value.txid,
            Err(:final failure) => fail('broadcast: ${failure.logCode}'),
          };
          afterBroadcast = revisions.record(descriptor.key)?.state.stamp;
          afterAcceptance = await stores.spendGate.check(descriptor.key);
          // Snapshot the first request's reply before allowing the server to
          // expose the broadcast to the refetch.
          await fixture.exposeBroadcastsAfterHistories(4, true);
        } finally {
          await pause.resume();
        }
        completed(await syncing);
        expect(
          afterBroadcast,
          before,
          reason: 'revision alone cannot detect acceptance',
        );
        expect(afterAcceptance, BitcoinSpendStatus.pending);
        expect(
          await stores.spendGate.check(descriptor.key),
          BitcoinSpendStatus.ready,
        );
        expect((await fixture.requests()).fetchedTxids, contains(txid));
      },
    );

    test(
      'two wallets refetch after receive and preserve durable spend gates',
      () async {
        final other = BitcoinWalletDescriptor(
          key: WalletKey(id: 'second-wallet', network: descriptor.key.network),
          scriptType: descriptor.scriptType,
          origin: descriptor.origin,
          externalDescriptor: descriptor.externalDescriptor,
          internalDescriptor: descriptor.internalDescriptor,
        );
        final secondFixture = await ElectrumFixture.start(_walletScripts());
        addTearDown(secondFixture.close);
        final revisions = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        final reader = SqliteWalletRevisionReader(revisions);
        addTearDown(reader.close);

        final lanes = await Future.wait([
          for (final (wallet, server) in [
            (descriptor, fixture),
            (other, secondFixture),
          ])
            (() async {
              final catalog = SingleWalletCatalog(wallet);
              final writer = NativeWalletWriterRepository(
                documentsDirectory: dir.path,
                revisions: revisions,
                reader: reader,
                catalog: catalog,
                reservedAddresses: NoReservedAddresses(),
              );
              final engine = foregroundSync(
                dir.path,
                _PausedFixtureConnection(server.url),
              );
              final walletPath = nativeWalletStoragePath(dir.path, wallet.key);
              final installed = _Wallet.open(walletPath);
              try {
                final addresses = installed.wallet.revealAddressesTo(
                  keychain: bdk.KeychainKind.external_,
                  index: 2,
                );
                for (final address in addresses) {
                  address.address.dispose();
                }
                installed.wallet.persist(persister: installed.persister);
              } finally {
                installed.close();
              }
              await server.load('S6-incoming-last-revealed', 0);
              return (
                wallet: wallet,
                server: server,
                path: walletPath,
                catalog: catalog,
                writer: writer,
                engine: engine,
              );
            })(),
        ]);
        final prepares =
            <({WalletRevision stamp, FixturePhase phase, String spend})>[];
        for (final lane in lanes) {
          final initial = completed(await lane.engine.execute(lane.wallet));
          final stamp = initial.revision ?? fail('missing revision');
          final phase = await lane.server.load('S6-incoming-last-revealed', 1);
          final signed = _replacementSpend(lane.path, (
            txId: phase.ids['T1'] ?? fail('missing funding transaction'),
            vout: 0,
          ), 5000);
          final stores = openForeground(
            documentsDirectory: dir.path,
            catalog: lane.catalog,
            reservedAddresses: NoReservedAddresses(),
            freezes: MemoryFreezeStore(),
            inputReservations: _NoInputReservations(),
            connections: _PausedFixtureConnection(lane.server.url),
          );
          try {
            final accepted = await stores.spend.broadcast(
              signedForGeneration(
                key: lane.wallet.key,
                generation: stamp.generation,
                transaction: SignedBitcoinTransaction(signed),
              ),
            );
            final spend = switch (accepted) {
              Ok(:final value) => value.txid,
              Err(:final failure) => fail('broadcast: ${failure.logCode}'),
            };
            expect(
              await stores.spendGate.check(lane.wallet.key),
              BitcoinSpendStatus.pending,
            );
            prepares.add((stamp: stamp, phase: phase, spend: spend));
          } finally {
            await stores.close();
          }
          await lane.server.requests();
        }
        final pauses = await Future.wait([
          for (final lane in lanes) lane.server.pauseNextHistory(),
        ]);
        final passes = Future.wait([
          for (final lane in lanes) lane.engine.execute(lane.wallet),
        ]);
        try {
          await Future.wait([for (final pause in pauses) pause.reached])
              .timeout(const Duration(seconds: 5));
          final received = await Future.wait([
            for (final (index, lane) in lanes.indexed)
              lane.writer.receive(
                lane.wallet.key,
                expectedGeneration: prepares[index].stamp.generation,
                advance: true,
              ),
          ]);
          for (final result in received) {
            expect(
              result,
              isA<Ok<ReceiveAddressIssued, SyncFailure>>().having(
                (result) => result.value.index,
                'index',
                3,
              ),
            );
          }
        } finally {
          await Future.wait([for (final pause in pauses) pause.resume()]);
        }
        final results = await passes;
        final durable = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(durable.close);
        final obligations = SpendGateStoreDatasource.openExisting(
          spendGateStorePath(dir.path),
        );
        addTearDown(obligations.close);
        for (final (index, lane) in lanes.indexed) {
          final completion = completed(results[index]);
          final expected = prepares[index];
          final record = durable.record(lane.wallet.key);
          expect(record?.state.stamp, completion.revision);
          expect(record?.state.stamp.revision, expected.stamp.revision + 2);
          expect(record?.issued, 3);
          expect(record?.intent, isNull);
          expect(obligations.tracked(lane.wallet), [expected.spend]);
          expect(
            obligations.isObserved(lane.wallet.key, expected.spend),
            isFalse,
          );
          final gate = BitcoinSpendGate(
            documentsDirectory: dir.path,
            revisions: durable,
            catalog: lane.catalog,
          );
          expect(await gate.check(lane.wallet.key), BitcoinSpendStatus.pending);
          final stored = _Wallet.open(lane.path);
          try {
            expect(
              stored.wallet.derivationIndex(
                keychain: bdk.KeychainKind.external_,
              ),
              3,
            );
            expect(
              _observe(stored.wallet, expected.phase.ids),
              expected.phase.truth,
            );
          } finally {
            stored.close();
          }
          expect(
            (await lane.server.requests())
                .counts['blockchain.headers.subscribe'],
            2,
          );
        }
      },
    );

    for (final cancelFails in [false, true]) {
      test('same-revision change reveal with cancellation failure=$cancelFails', () async {
        sync = foregroundSync(dir.path, _PausedFixtureConnection(fixture.url));
        await fixture.load('S10-no-change', 0);
        final initial = completed(await sync.execute(descriptor));
        final revisions = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        final gate = BitcoinSpendGate(
          documentsDirectory: dir.path,
          revisions: revisions,
          catalog: SingleWalletCatalog(descriptor),
        );
        await fixture.requests();
        final pause = await fixture.pauseNextHistory();
        final syncing = sync.execute(descriptor);
        try {
          await pause.reached.timeout(const Duration(seconds: 5));
          if (cancelFails) {
            final db = sqlite3.open(revisionStorePath(dir.path));
            try {
              // Fail the same-stamp cancellation but permit reconciliation to
              // increment the stamp. An unauthorized retry can reach Electrum.
              db.execute('''
              CREATE TRIGGER fail_stale_cancel BEFORE UPDATE ON revisions
              WHEN OLD.intent = 'sync' AND NEW.intent IS NULL
                AND OLD.revision = NEW.revision
              BEGIN SELECT RAISE(ABORT, 'fixture cancellation failure'); END
            ''');
            } finally {
              db.close();
            }
          }
          final admitted = await gate.acquire(descriptor.key);
          if (admitted is! BitcoinSpendAdmission) {
            fail('could not acquire spend lease');
          }
          try {
            // Model only the durable index side effect of a refused build using
            // the actual spend lease and native SQLite wallet, no revision bump.
            final store = _Wallet.open(path);
            try {
              final revealed = store.wallet.revealAddressesTo(
                keychain: bdk.KeychainKind.internal,
                index: 1,
              );
              for (final entry in revealed) {
                entry.address.dispose();
              }
              expect(store.wallet.persist(persister: store.persister), isTrue);
            } finally {
              store.close();
            }
            expect(
              revisions.record(descriptor.key)?.state.stamp,
              initial.revision,
            );
          } finally {
            admitted.close();
          }
        } finally {
          await pause.resume();
        }
        final result = await syncing;
        final requests = await fixture.requests();
        if (cancelFails) {
          final pending = revisions.record(descriptor.key);
          expect(requests.counts['blockchain.headers.subscribe'], 1);
          expect(pending?.intent, WriteIntent.sync);
          expect(pending?.state.stamp, initial.revision);
          expect(
            result,
            isA<Err<SyncCompletion, SyncFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<SyncStorageFailure>(),
            ),
          );
          return;
        }
        completed(result);
        expect(requests.counts['blockchain.scripthash.get_history'], 9);
        final script =
            _walletScripts()['int1'] ?? fail('missing change script');
        expect(requests.scriptHashes, contains(_scripthash(script)));
        final reopened = _Wallet.open(path);
        try {
          expect(
            reopened.wallet.derivationIndex(
              keychain: bdk.KeychainKind.internal,
            ),
            1,
          );
        } finally {
          reopened.close();
        }
      });
    }

    for (final blockedPhase in ['begin', 'finish', 'stale cancellation']) {
      test('metadata BUSY in $blockedPhase never refetches', () async {
        final blocksBegin = blockedPhase == 'begin';
        sync = foregroundSync(dir.path, _PausedFixtureConnection(fixture.url));
        await fixture.load('S10-no-change', 0);
        final before =
            completed(await sync.execute(descriptor)).revision ??
            fail('missing revision');
        final metadata = revisionStorePath(dir.path);
        final revisions = RevisionStoreDatasource.openExisting(metadata);
        addTearDown(revisions.close);
        final metadataBlocker = sqlite3.open(metadata);
        addTearDown(metadataBlocker.close);
        final walletBlocker = sqlite3.open(path);
        addTearDown(walletBlocker.close);
        int height() {
          final store = _Wallet.open(path);
          final tip = store.wallet.latestCheckpoint();
          try {
            return tip.height;
          } finally {
            tip.hash.dispose();
            store.close();
          }
        }

        final oldHeight = height();
        await fixture.advanceTip();
        await fixture.requests();
        final pause = await fixture.pauseNextHistory();
        final syncing = sync.execute(descriptor);
        try {
          await pause.reached.timeout(const Duration(seconds: 5));
          if (blocksBegin) {
            metadataBlocker.execute('BEGIN IMMEDIATE');
          } else {
            if (blockedPhase == 'stale cancellation') {
              final store = _Wallet.open(path);
              try {
                final revealed = store.wallet.revealAddressesTo(
                  keychain: bdk.KeychainKind.internal,
                  index: 1,
                );
                for (final entry in revealed) {
                  entry.address.dispose();
                }
                expect(
                  store.wallet.persist(persister: store.persister),
                  isTrue,
                );
              } finally {
                store.close();
              }
            }
            expect(
              walletBlocker.select('PRAGMA journal_mode').single.values.single,
              'delete',
            );
            walletBlocker.execute('BEGIN EXCLUSIVE');
          }
        } finally {
          await pause.resume();
        }
        if (!blocksBegin) {
          try {
            // Fresh native load cannot pass the exclusive lock. Take the
            // metadata write lock only after the durable intent is visible.
            final watch = Stopwatch()..start();
            while (revisions.record(descriptor.key)?.intent !=
                WriteIntent.sync) {
              if (watch.elapsed > const Duration(seconds: 3)) {
                fail('missing sync intent');
              }
              await Future<void>.delayed(const Duration(milliseconds: 2));
            }
            metadataBlocker.execute('BEGIN IMMEDIATE');
          } finally {
            walletBlocker.execute('ROLLBACK');
          }
        }
        try {
          expect(
            await syncing,
            isA<Err<SyncCompletion, SyncFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<SyncBusyFailure>(),
            ),
          );
          expect(
            (await fixture.requests()).counts['blockchain.headers.subscribe'],
            1,
          );
          final record = revisions.record(descriptor.key);
          expect(record?.state.stamp, before);
          expect(record?.intent, blocksBegin ? isNull : WriteIntent.sync);
          expect(
            height(),
            blockedPhase == 'finish' ? oldHeight + 1 : oldHeight,
          );
        } finally {
          metadataBlocker.execute('ROLLBACK');
        }
      });
    }

    for (final fails in [false, true]) {
      test(
        'deleting during fetch fences the result and sidecar (fetch fails=$fails)',
        () async {
          sync = foregroundSync(
            dir.path,
            _PausedFixtureConnection(fixture.url),
          );
          await fixture.load('S1-reorg-reconfirmed', 0);
          final initial = completed(await sync.execute(descriptor));
          final before = initial.revision ?? fail('missing revision');
          final revisions = RevisionStoreDatasource.openExisting(
            revisionStorePath(dir.path),
          );
          addTearDown(revisions.close);
          final reader = SqliteWalletRevisionReader(revisions);
          addTearDown(reader.close);
          final writer = NativeWalletWriterRepository(
            revisions: revisions,
            reader: reader,
            documentsDirectory: dir.path,
            catalog: SingleWalletCatalog(descriptor),
            reservedAddresses: NoReservedAddresses(),
          );
          await fixture.load('S1-reorg-reconfirmed', 1);
          final pause = await fixture.pauseNextHistory();
          final syncing = sync.execute(descriptor);
          try {
            await pause.reached.timeout(const Duration(seconds: 5));
            if (fails) await fixture.failHistoriesAfter(0);
            expect(
              await writer.delete(
                descriptor.key,
                expectedGeneration: before.generation,
              ),
              isA<Ok<WriterOutcome, SyncFailure>>(),
            );
          } finally {
            await pause.resume();
          }
          try {
            expect(
              await syncing,
              isA<Err<SyncCompletion, SyncFailure>>().having(
                (result) => result.failure,
                'failure',
                isA<SyncNotFoundFailure>(),
              ),
            );
          } finally {
            if (fails) await fixture.failHistoriesAfter(null);
          }
          expect(
            revisions.record(descriptor.key)?.state.lifecycle,
            WalletLifecycle.deleted,
          );
          expect(File(path).existsSync(), isFalse);
          expect(
            File(ElectrumCacheDatasource.pathFor(path)).existsSync(),
            isFalse,
          );
        },
      );
    }

    test(
      'detached discovery preserves the reconfirmed payment after a reorg',
      () async {
        await fixture.load('S1-reorg-reconfirmed', 0);
        final before =
            completed(await sync.execute(descriptor)).revision ??
            fail('Missing baseline revision');
        final phase = await fixture.load('S1-reorg-reconfirmed', 1);
        await fixture.requests();
        final after = completed(await sync.execute(descriptor, discover: true));
        expect(after.revision?.revision, before.revision + 1);
        expect(
          (await fixture.requests()).counts['blockchain.headers.subscribe'],
          2,
        );
        final reopened = _Wallet.open(path);
        try {
          expect(_observe(reopened.wallet, phase.ids), phase.truth);
        } finally {
          reopened.close();
        }
      },
    );

    test(
      'the revealed request connects after a large tip advance during FULL',
      () async {
        sync = foregroundSync(dir.path, _PausedFixtureConnection(fixture.url));
        await fixture.load('S10-no-change', 0);
        final initial = completed(await sync.execute(descriptor));
        final before = initial.revision ?? fail('missing revision');
        final revisions = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        await fixture.advanceTip();
        await fixture.requests();
        final pause = await fixture.pauseNextHistory();
        final syncing = sync.execute(descriptor, discover: true);
        try {
          await pause.reached.timeout(const Duration(seconds: 5));
          // The second scan is based on the first scan's checkpoint, even
          // when the server's eight-block suffix no longer contains it.
          for (var i = 0; i < 9; i++) {
            await fixture.advanceTip();
          }
        } finally {
          await pause.resume();
        }
        final completion = completed(await syncing);
        expect(
          completion.revision?.revision,
          before.revision + 1,
          reason: 'one persist with no rejected update or refetch',
        );
        final after = revisions.record(descriptor.key);
        expect(after?.state.stamp, completion.revision);
        expect(after?.state.syncFailed, isFalse);
        expect(after?.intent, isNull);
        expect(
          (await fixture.requests()).counts['blockchain.headers.subscribe'],
          2,
        );
      },
    );

    for (final refetchFails in [false, true]) {
      test(
        'native checkpoint divergence rejects commit before bounded refetch (failure=$refetchFails)',
        () async {
          await fixture.load('S10-no-change', 0);
          final before =
              completed(await sync.execute(descriptor)).revision ??
              fail('Missing baseline revision');
          final revisions = RevisionStoreDatasource.openExisting(
            revisionStorePath(dir.path),
          );
          addTearDown(revisions.close);
          final other = await ElectrumFixture.start(_walletScripts());
          addTearDown(other.close);
          await other.load('S10-no-change', 0);
          await other.advanceTip();
          for (var i = 0; i < 10; i++) {
            await fixture.advanceTip();
          }
          await fixture.requests();
          final pause = await fixture.pauseNextHistory();
          final syncing = foregroundSync(
            dir.path,
            _PausedFixtureConnection(fixture.url),
          ).execute(descriptor, discover: true);
          late Uint8List externallyCommitted;
          try {
            await pause.reached.timeout(const Duration(seconds: 5));
            // Deliberate fault injection: change the native checkpoint without
            // updating the app revision, as an out-of-band store write would.
            final lock = switch (WriterLock.acquire(dir.path, descriptor.key)) {
              Ok(:final value) => value,
              Err(:final failure) => fail('Unexpected ${failure.runtimeType}'),
            };
            try {
              _scan(other, path, cached: false);
            } finally {
              lock.release();
            }
            externallyCommitted = File(path).readAsBytesSync();
            expect(revisions.record(descriptor.key)?.state.stamp, before);
            if (refetchFails) await fixture.failHistoriesAfter(104);
          } finally {
            await pause.resume();
            await syncing;
            if (refetchFails) await fixture.failHistoriesAfter(null);
          }
          final after =
              revisions.record(descriptor.key) ?? fail('Missing revision');
          if (refetchFails) {
            expect(await syncing, isA<Err<SyncCompletion, SyncFailure>>());
            expect(after.state.stamp.revision, before.revision + 1);
            expect(after.state.syncFailed, isTrue);
            expect(File(path).readAsBytesSync(), externallyCommitted);
          } else {
            final completion = completed(await syncing);
            expect(after.state.stamp, completion.revision);
            expect(after.state.stamp.revision, before.revision + 2);
            expect(after.state.syncFailed, isFalse);
          }
          expect(after.intent, isNull);
          expect(
            (await fixture.requests()).counts['blockchain.headers.subscribe'],
            refetchFails ? 3 : 4,
          );
        },
      );
    }

    for (final scenario in electrumFixtureScenarios) {
      test('first scan then routine/discovery parity: $scenario', () async {
        await fixture.load(scenario, 0);
        expect(
          completed(await sync.execute(descriptor)).mode,
          SyncMode.initialScan,
        );
        final phase = await fixture.load(scenario, 1);
        await fixture.requests();
        final discovery = scenario == 'S7-incoming-unrevealed-in-gap';
        expect(
          completed(await sync.execute(descriptor, discover: discovery)).mode,
          discovery ? SyncMode.discovery : SyncMode.revealedScripts,
        );
        final reopened = _Wallet.open(path);
        try {
          expect(_observe(reopened.wallet, phase.ids), phase.truth);
        } finally {
          reopened.close();
        }
        expect(connections.routeActive, isFalse);
      });
    }

    test(
      'routine skips unrevealed scripts; explicit discovery finds them',
      () async {
        await fixture.load('S7-incoming-unrevealed-in-gap', 0);
        completed(await sync.execute(descriptor));
        final phase = await fixture.load('S7-incoming-unrevealed-in-gap', 1);
        completed(await sync.execute(descriptor));
        var reopened = _Wallet.open(path);
        expect(_observe(reopened.wallet, phase.ids), isNot(contains('T4')));
        reopened.close();
        completed(await sync.execute(descriptor, discover: true));
        reopened = _Wallet.open(path);
        expect(_observe(reopened.wallet, phase.ids), phase.truth);
        reopened.close();
      },
    );

    /// Provisions a store whose only wallet payment, T4, pays [keychain] index
    /// 30, revealed beyond stop gap 20 before the checked pass. With
    /// [scanFirst] the store is scanned before the reveal, so the checked pass
    /// runs above height zero; otherwise it is the store's first scan.
    Future<(SyncMode, Map<String, String>, FixturePhase)> payRevealedIndex30(
      bdk.KeychainKind keychain, {
      required bool scanFirst,
      required bool discover,
    }) async {
      final probe = _Wallet.open(path);
      final script = _hex(
        probe.wallet
            .peekAddress(keychain: keychain, index: 30)
            .address
            .scriptPubkey()
            .toBytes(),
      );
      probe.close();
      File(path).deleteSync();
      final isolated = await ElectrumFixture.start({
        for (final name in _walletScripts().keys) name: '0014${'cd' * 20}',
        'ext5': script,
      });
      addTearDown(isolated.close);
      sync = foregroundSync(dir.path, FixtureConnections([isolated.url]));
      final revisions = RevisionStoreDatasource.openForeground(
        revisionStorePath(dir.path),
      );
      try {
        final writer = NativeWalletWriterRepository(
          revisions: revisions,
          reader: SqliteWalletRevisionReader(revisions),
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
        );
        expect(
          await writer.create(descriptor.key, expectedGeneration: 0),
          isA<Ok>(),
        );
      } finally {
        revisions.close();
      }
      await isolated.load('S7-incoming-unrevealed-in-gap', 0);
      if (scanFirst) completed(await sync.execute(descriptor));
      final store = _Wallet.open(path);
      store.wallet.revealAddressesTo(keychain: keychain, index: 30);
      store.wallet.persist(persister: store.persister);
      store.close();
      final phase = await isolated.load('S7-incoming-unrevealed-in-gap', 1);
      final mode = completed(await sync.execute(descriptor, discover: discover))
          .mode;
      final reopened = _Wallet.open(path);
      try {
        return (mode, _observe(reopened.wallet, phase.ids), phase);
      } finally {
        reopened.close();
      }
    }

    for (final keychain in [
      bdk.KeychainKind.external_,
      bdk.KeychainKind.internal,
    ]) {
      test('discovery finds a payment to revealed ${keychain.name} index 30 '
          'beyond stop gap 20', () async {
        final (mode, seen, phase) = await payRevealedIndex30(
          keychain,
          scanFirst: true,
          discover: true,
        );
        expect(mode, SyncMode.discovery);
        expect(seen, {'T4': phase.truth['T4']});
      });
    }

    test(
      'the first scan finds a payment to an index revealed beyond the stop gap',
      () async {
        final (mode, seen, phase) = await payRevealedIndex30(
          bdk.KeychainKind.external_,
          scanFirst: false,
          discover: false,
        );
        expect(mode, SyncMode.initialScan);
        expect(seen, {'T4': phase.truth['T4']});
      },
    );

    for (final discover in [false, true]) {
      test(
        'empty wallet needs only one full scan (discovery=$discover)',
        () async {
          File(path).deleteSync();
          final installed = _Wallet.open(path);
          String scriptAt(int index) => _hex(
            installed.wallet
                .peekAddress(keychain: bdk.KeychainKind.external_, index: index)
                .address
                .scriptPubkey()
                .toBytes(),
          );
          final near = scriptAt(30);
          final far = scriptAt(45);
          installed.wallet.revealAddressesTo(
            keychain: bdk.KeychainKind.external_,
            index: 30,
          );
          installed.wallet.persist(persister: installed.persister);
          installed.close();
          final server = await ElectrumFixture.start({
            for (final name in _walletScripts().keys) name: '0014${'cd' * 20}',
            'ext1': near,
            'ext5': far,
          });
          addTearDown(server.close);
          final scanning = foregroundSync(
            dir.path,
            FixtureConnections([server.url]),
          );
          final revisions = RevisionStoreDatasource.openExisting(
            revisionStorePath(dir.path),
          );
          addTearDown(revisions.close);
          final reader = SqliteWalletRevisionReader(revisions);
          addTearDown(reader.close);
          final writer = NativeWalletWriterRepository(
            revisions: revisions,
            reader: reader,
            documentsDirectory: dir.path,
            catalog: SingleWalletCatalog(descriptor),
            reservedAddresses: NoReservedAddresses(),
          );
          expect(
            await writer.create(
              descriptor.key,
              expectedGeneration: 0,
              existingOnly: true,
            ),
            isA<Ok<WriterOutcome, SyncFailure>>(),
          );
          await server.load('S7-incoming-unrevealed-in-gap', 0);
          if (discover) {
            completed(await scanning.execute(descriptor));
            ElectrumCacheDatasource.delete(path);
            // sqlite cannot open a directory as a sidecar.
            Directory(ElectrumCacheDatasource.pathFor(path)).createSync();
            expect(ElectrumCacheDatasource.open(path), isNull);
          }
          // T2 and T4 pay the revealed and unrevealed addresses, respectively.
          final phase = await server.load('revealed-and-unrevealed', 1);
          await server.requests();
          expect(
            completed(await scanning.execute(descriptor, discover: discover))
                .mode,
            discover ? SyncMode.discovery : SyncMode.initialScan,
          );
          final reopened = _Wallet.open(path);
          try {
            expect(_observe(reopened.wallet, phase.ids), {
              'T2': phase.truth['T2'],
              'T4': phase.truth['T4'],
            });
          } finally {
            reopened.close();
          }
          final requests = await server.requests();
          expect(
            requests.scriptHashes,
            containsAll([_scripthash(near), _scripthash(far)]),
          );
          expect(requests.counts['blockchain.headers.subscribe'], 1);
          expect(requests.counts['blockchain.scripthash.get_history'], 150);
        },
      );
    }

    test(
      'a failed canonical read without a sidecar still fetches both scans',
      () async {
        File(path).deleteSync();
        final installed = _Wallet.open(path);
        try {
          for (final address in installed.wallet.revealAddressesTo(
            keychain: bdk.KeychainKind.external_,
            index: 30,
          )) {
            address.address.dispose();
          }
          installed.wallet.persist(persister: installed.persister);
        } finally {
          installed.close();
        }
        await fixture.load('S10-no-change', 0);
        await fixture.requests();
        Directory(ElectrumCacheDatasource.pathFor(path)).createSync();
        final diagnostics = ReceivePort();
        addTearDown(diagnostics.close);
        final lock = switch (WriterLock.acquire(dir.path, descriptor.key)) {
          Ok(:final value) => value,
          Err(:final failure) => fail('Unexpected ${failure.runtimeType}'),
        };
        var reads = 0;
        final pass = (() {
          try {
            return prepareBitcoinSync(
              SyncParams(
                descriptor,
                dir.path,
                WalletConnection(
                  url: fixture.url,
                  timeout: const Duration(seconds: 5),
                  retry: 0,
                  stopGap: 20,
                  validateDomain: false,
                ),
                false,
                0,
                diagnostics.sendPort,
                false,
                true,
                false,
                1,
              ),
              descriptor,
              readCanonicalTransactions: (_) {
                reads++;
                throw const FormatException('fixture canonical read failure');
              },
            );
          } finally {
            lock.release();
          }
        })();
        addTearDown(pass.close);
        expect(reads, 1);
        expect(await pass.fetch(), isA<Ok<void, SyncFailure>>());
        final requests = await fixture.requests();
        expect(requests.counts['blockchain.headers.subscribe'], 2);
        expect(requests.counts['blockchain.scripthash.get_history'], 181);
      },
    );

    // Routine scans still cover the revealed range without querying a gap.
    test(
      'revealed scripts find a payment at index 30 beyond stop gap 20',
      () async {
        final installed = _Wallet.open(path);
        final script = _hex(
          installed.wallet
              .peekAddress(keychain: bdk.KeychainKind.external_, index: 30)
              .address
              .scriptPubkey()
              .toBytes(),
        );
        installed.close();
        File(path).deleteSync();
        // Only T4 pays this wallet; the fixture's initial T1 is foreign.
        final isolated = await ElectrumFixture.start({
          for (final name in _walletScripts().keys) name: '0014${'cd' * 20}',
          'ext5': script,
        });
        addTearDown(isolated.close);
        sync = foregroundSync(dir.path, FixtureConnections([isolated.url]));
        final revisions = RevisionStoreDatasource.openForeground(
          revisionStorePath(dir.path),
        );
        final writer = NativeWalletWriterRepository(
          revisions: revisions,
          reader: SqliteWalletRevisionReader(revisions),
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
        );
        try {
          expect(
            await writer.create(descriptor.key, expectedGeneration: 0),
            isA<Ok>(),
          );
          await isolated.load('S7-incoming-unrevealed-in-gap', 0);
          expect(
            completed(await sync.execute(descriptor)).mode,
            SyncMode.initialScan,
          );
          for (var index = 0; index <= 30; index++) {
            final issued = await writer.receive(
              descriptor.key,
              expectedGeneration: 1,
              advance: index > 0,
            );
            expect(issued, isA<Ok<ReceiveAddressIssued, SyncFailure>>());
            expect(
              (issued as Ok<ReceiveAddressIssued, SyncFailure>).value.index,
              index,
            );
          }
        } finally {
          revisions.close();
        }
        final phase = await isolated.load('S7-incoming-unrevealed-in-gap', 1);
        expect(
          completed(await sync.execute(descriptor, discover: false)).mode,
          SyncMode.revealedScripts,
        );
        final reopened = _Wallet.open(path);
        try {
          expect(_observe(reopened.wallet, phase.ids), {
            'T4': phase.truth['T4'],
          });
        } finally {
          reopened.close();
        }
      },
    );

    test(
      'concurrent routine calls share one operation and paired events',
      () async {
        await fixture.load('S10-no-change', 0);
        final started = <WalletKey>[];
        final runsStarted = <SyncStarted>[];
        final finished = <SyncFinished>[];
        final a = sync.started.listen(started.add);
        final b = sync.finished.listen(finished.add);
        final c = sync.runsStarted.listen(runsStarted.add);
        addTearDown(a.cancel);
        addTearDown(b.cancel);
        addTearDown(c.cancel);
        final first = sync.execute(descriptor);
        final second = sync.execute(descriptor);
        expect(identical(first, second), isTrue);
        expect(sync.isSyncing(walletId: descriptor.key.id), isTrue);
        completed(await first);
        await Future<void>.delayed(Duration.zero);
        expect(started, hasLength(1));
        expect(finished, hasLength(1));
        expect(runsStarted, hasLength(1));
        expect(runsStarted.single.key, descriptor.key);
        expect(runsStarted.single.runId, greaterThan(0));
        expect(finished.single.runId, runsStarted.single.runId);
        expect(sync.isSyncing(), isFalse);
      },
    );

    test('sync diagnostics persist without wallet data', () async {
      await fixture.load(electrumFixtureScenarios.first, 0);
      final before = (await log.readLogs()).length;
      completed(await sync.execute(descriptor));
      final lines = (await log.readLogs()).skip(before).join('\n');
      expect(lines, contains('Electrum sync started'));
      expect(lines, isNot(contains('event=lease_acquire')));
      expect(
        lines,
        contains('Wallet writer finished intent=sync outcome=committed'),
      );
      expect(lines, matches(r'Electrum sync finished[^\n]*mode=initialScan'));
      expect(lines, contains('cache=ok'));
      expect(lines, contains('route=direct stop_gap=20'));
      expect(lines, isNot(contains('Electrum sync connection network=')));
      expect(lines, isNot(contains(descriptor.key.id)));
      expect(lines, isNot(contains(descriptor.externalDescriptor)));
      expect(lines, isNot(contains(fixture.url)));
    });

    test('persistent failures log once and recovery is persisted', () async {
      await fixture.load(electrumFixtureScenarios.first, 0);
      final before = (await log.readLogs()).length;
      final saved = File(path).readAsBytesSync();
      File(path).deleteSync();
      expect(await sync.execute(descriptor), isA<Err>());
      expect(await sync.execute(descriptor), isA<Err>());
      File(path).writeAsBytesSync(saved);
      completed(await sync.execute(descriptor));
      final lines = (await log.readLogs()).skip(before).toList();
      expect(
        lines.join(),
        matches(r'Electrum sync failed[^\n]*category=not_found'),
      );
      expect(lines.join(), isNot(contains('category=[REDACTED]')));
      expect(
        lines.where((line) => line.contains('Electrum sync failed')).length,
        1,
      );
      expect(
        lines
            .where(
              (line) =>
                  line.contains('Electrum sync finished') &&
                  line.contains('recovered=true'),
            )
            .length,
        1,
      );
    });

    test('discovery queued behind a routine call still scans', () async {
      await fixture.load('S10-no-change', 0);
      final first = sync.execute(descriptor);
      final discovery = sync.execute(descriptor, discover: true);
      expect(completed(await first).mode, SyncMode.initialScan);
      expect(completed(await discovery).mode, SyncMode.discovery);
      expect(connections.attempts, 2);
    });

    test('fallback happens before opening the native store', () async {
      await fixture.load('S10-no-change', 0);
      connections = FixtureConnections(['tcp://127.0.0.1:0', fixture.url]);
      sync = foregroundSync(dir.path, connections);
      completed(await sync.execute(descriptor));
      expect(connections.attempts, 2);
    });

    test('the worker never creates the revision store', () async {
      final elsewhere = Directory.systemTemp.createTempSync(
        'electrum_no_store_',
      );
      addTearDown(() => elsewhere.deleteSync(recursive: true));
      File(path)
          .copySync(nativeWalletStoragePath(elsewhere.path, descriptor.key));
      final worker = ElectrumSync(
        connections: FixtureConnections([fixture.url]),
        documentsDirectory: () async => elsewhere.path,
        readRevision: (_) async => const Err(SyncNotFoundFailure()),
      );
      final result = await worker.execute(descriptor);
      expect(
        (result as Err<SyncCompletion, SyncFailure>).failure,
        isA<SyncStorageFailure>(),
      );
      expect(
        Directory('${elsewhere.path}/transaction_sync').existsSync(),
        isFalse,
      );
    });

    test('corrupt native store is preserved and never retried', () async {
      File(path).writeAsStringSync('corrupted native wallet');
      connections = FixtureConnections([fixture.url, fixture.url]);
      sync = foregroundSync(dir.path, connections);
      expect(
        await sync.execute(descriptor),
        isA<Err<SyncCompletion, SyncFailure>>(),
      );
      expect(connections.attempts, 1);
      expect(File(path).readAsStringSync(), 'corrupted native wallet');
    });

    test('a failed persist does not fallback or report success', () async {
      await fixture.load('S10-no-change', 0);
      final initial = completed(await sync.execute(descriptor));
      final before = initial.revision ?? fail('missing revision');
      final revisions = RevisionStoreDatasource.openExisting(
        revisionStorePath(dir.path),
      );
      addTearDown(revisions.close);
      final original = _Wallet.open(path);
      final checkpoint = original.wallet.latestCheckpoint();
      final height = checkpoint.height;
      checkpoint.hash.dispose();
      original.close();
      await fixture.advanceTip();
      await fixture.requests();
      final blocker = sqlite3.open(path);
      blocker.execute(
        "CREATE TRIGGER fail_persist BEFORE INSERT ON bdk_blocks "
        "BEGIN SELECT RAISE(ABORT, 'fixture persist failure'); END",
      );
      connections = FixtureConnections([fixture.url, fixture.url]);
      sync = foregroundSync(dir.path, connections);
      try {
        final result = await sync.execute(descriptor);
        expect(result, isA<Err<SyncCompletion, SyncFailure>>());
        if (result case Err(:final failure)) {
          expect(failure, isA<SyncStorageFailure>());
        }
        expect(connections.attempts, 1);
        final failed = revisions.record(descriptor.key);
        expect(failed?.intent, isNull);
        expect(failed?.state.syncFailed, isTrue);
        expect(failed?.state.stamp.revision, before.revision + 1);
        expect(
          (await fixture.requests())
              .counts['blockchain.scripthash.get_history'],
          greaterThan(0),
        );
      } finally {
        blocker.execute('DROP TRIGGER fail_persist');
        blocker.close();
      }
      final reopened = _Wallet.open(path);
      final after = reopened.wallet.latestCheckpoint();
      try {
        expect(after.height, height);
      } finally {
        after.hash.dispose();
        reopened.close();
      }
      completed(await sync.execute(descriptor));
      expect(revisions.record(descriptor.key)?.state.syncFailed, isFalse);
    });

    test(
      'detached persist failure does not publish staged spend evidence',
      () async {
        await fixture.load('S10-no-change', 0);
        final before =
            completed(await sync.execute(descriptor)).revision ??
            fail('Missing baseline revision');
        await fixture.advanceTip();
        final diagnostics = ReceivePort();
        addTearDown(diagnostics.close);
        WriterLock acquire() =>
            switch (WriterLock.acquire(dir.path, descriptor.key)) {
              Ok(:final value) => value,
              Err(:final failure) => fail('Unexpected ${failure.logCode}'),
            };
        final preparing = acquire();
        final pass = (() {
          try {
            return prepareBitcoinSync(
              SyncParams(
                descriptor,
                dir.path,
                WalletConnection(
                  url: fixture.url,
                  timeout: const Duration(seconds: 5),
                  retry: 0,
                  stopGap: 20,
                  validateDomain: false,
                ),
                false,
                before.generation,
                diagnostics.sendPort,
                false,
                true,
                false,
                1,
              ),
              descriptor,
            );
          } finally {
            preparing.release();
          }
        })();
        addTearDown(pass.close);
        pass.trackSpendTransactions({'ab' * 32: {}});
        expect(await pass.fetch(), isA<Ok<void, SyncFailure>>());

        final committing = acquire();
        final native = sqlite3.open(path);
        try {
          native.execute(
            "CREATE TRIGGER fail_persist BEFORE INSERT ON bdk_blocks "
            "BEGIN SELECT RAISE(ABORT, 'fixture persist failure'); END",
          );
          var staged = false;
          final outcome = await pass.commit(
            descriptor,
            null,
            markMutation: () => staged = true,
            reportChanges: (_) => fail('Persist did not return changes'),
            reportSpendEvidence: (_) =>
                fail('Unpersisted evidence was published'),
          );
          expect(staged, isTrue);
          expect(
            outcome.result,
            isA<Err<SyncCompletion, SyncFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<SyncStorageFailure>(),
            ),
          );
        } finally {
          native.close();
          committing.release();
        }
      },
    );

    test(
      'Liquid warns about SOCKS and still checks the native store',
      () async {
        final liquid = LiquidWalletDescriptor(
          key: WalletKey(id: 'liquid', network: LiquidNetwork.testnet),
          scriptType: ScriptType.bip84,
          origin: 'fixture',
          combinedCtDescriptor:
              'ct(slip77(PRIVACY_PLACEHOLDER),elwpkh(public))',
        );
        connections = FixtureConnections([
          fixture.url,
        ], socks5: '127.0.0.1:9050');
        sync = foregroundSync(dir.path, connections);
        await fixture.requests();
        final result = await sync.execute(liquid);
        expect(result, isA<Err<SyncCompletion, SyncFailure>>());
        if (result case Err(:final failure)) {
          expect(failure, isA<SyncNotFoundFailure>());
        }
        expect((await fixture.requests()).counts, isEmpty);
      },
    );

    test(
      'writer contention skips native sync and emits a visible failure',
      () async {
        final acquisition = WriterLock.acquire(
          (dir.path),
          descriptor.key,
        ) as Ok<WriterLock, SyncFailure>;
        try {
          final finished = sync.finished.first;
          final result = await sync.execute(descriptor);
          expect(result, isA<Err<SyncCompletion, SyncFailure>>());
          expect((result as Err).failure, isA<SyncBusyFailure>());
          expect((await finished).result, same(result));
          final reopened = _Wallet.open(path);
          expect(reopened.wallet.latestCheckpoint().height, 0);
          reopened.close();
        } finally {
          acquisition.value.release();
        }
      },
    );

    for (final scenario in [
      'confirmed conflict',
      'unconfirmed conflict',
      'confirmed nonconflict',
      'unknown replacement',
      'legacy missing inputs',
    ]) {
      test('never-observed accepted spend: $scenario', () async {
        // T1 and T2 provide independent confirmed coins in this wallet.
        final phase = await fixture.load('S5-incoming-older-revealed', 1);
        final initial = completed(await sync.execute(descriptor));
        final input = (txId: phase.ids['T1'] ?? fail('missing T1'), vout: 0);
        final independent = (
          txId: phase.ids['T2'] ?? fail('missing T2'),
          vout: 0,
        );
        final original = _replacementSpend(path, input, 90000);
        final native = bdk.Transaction(transactionBytes: original);
        final txid = native.computeTxid();
        final originalId = txid.toString();
        txid.dispose();
        native.dispose();
        ForegroundStores openStores() => openForeground(
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
          freezes: MemoryFreezeStore(),
          inputReservations: _NoInputReservations(),
          connections: connections,
        );
        var stores = openStores();
        addTearDown(() => stores.close());
        final receipt = await stores.spend.broadcast(
          signedForGeneration(
            key: descriptor.key,
            generation: initial.revision!.generation,
            transaction: SignedBitcoinTransaction(original),
          ),
        );
        expect(receipt, isA<Ok<SpendReceipt, SyncFailure>>());
        expect(
          (receipt as Ok<SpendReceipt, SyncFailure>).value.durable,
          isTrue,
        );
        expect(
          await stores.spendGate.check(descriptor.key),
          BitcoinSpendStatus.pending,
        );
        if (scenario == 'legacy missing inputs') {
          final db = sqlite3.open(spendGateStorePath(dir.path));
          db.execute('UPDATE broadcasts SET inputs=NULL WHERE txid=?', [
            originalId,
          ]);
          db.close();
        }

        // Bull never imports T. Only another application's R is returned by
        // subsequent history requests, and no absence cancels T's obligation.
        await fixture.dropBroadcasts();
        String? replacementId;
        if (scenario != 'unknown replacement') {
          final replacement = bdk.Transaction(
            transactionBytes: _replacementSpend(
              path,
              scenario == 'confirmed nonconflict' ? independent : input,
              scenario == 'confirmed nonconflict' ? 40000 : 80000,
            ),
          );
          final client = bdk.ElectrumClient(
            url: fixture.url,
            socks5: null,
            timeout: 5,
            retry: 0,
            validateDomain: false,
          );
          try {
            final id = client.transactionBroadcast(tx: replacement);
            try {
              replacementId = id.toString();
              if (scenario != 'unconfirmed conflict') {
                await fixture.confirmBroadcast(id.toString());
              } else {
                await fixture.exposeBroadcasts(true);
              }
            } finally {
              id.dispose();
            }
          } finally {
            client.dispose();
            replacement.dispose();
          }
        }
        completed(await sync.execute(descriptor, discover: true));
        final ready = scenario == 'confirmed conflict';
        final expected = ready
            ? BitcoinSpendStatus.ready
            : BitcoinSpendStatus.pending;

        Future<void> assertReopened() async {
          final wallet = _Wallet.open(path);
          final originalTxid = bdk.Txid.fromString(hex: originalId);
          try {
            expect(
              wallet.wallet.getTx(txid: originalTxid),
              isNull,
              reason:
                  'T must never have been imported, including after restart',
            );
            if (replacementId case final id?) {
              final nativeId = bdk.Txid.fromString(hex: id);
              final replacement = wallet.wallet.getTx(txid: nativeId);
              nativeId.dispose();
              expect(replacement, isNotNull);
              if (replacement case final transaction?) {
                expect(
                  transaction.chainPosition is bdk.ConfirmedChainPosition,
                  scenario != 'unconfirmed conflict',
                );
              }
            }
            if (ready) {
              final coins = wallet.wallet.listUnspent();
              try {
                expect(
                  coins.any(
                    (coin) =>
                        coin.outpoint.txid.toString() == independent.txId &&
                        coin.outpoint.vout == independent.vout,
                  ),
                  isTrue,
                );
              } finally {
                for (final coin in coins) {
                  coin.outpoint.txid.dispose();
                  coin.txout.scriptPubkey.dispose();
                  coin.txout.value.dispose();
                  if (coin.chainPosition case bdk.ConfirmedChainPosition(
                    :final confirmationBlockTime,
                    :final transitively,
                  )) {
                    confirmationBlockTime.blockId.hash.dispose();
                    transitively?.dispose();
                  }
                }
              }
            }
          } finally {
            originalTxid.dispose();
            wallet.close();
          }
          final revisions = RevisionStoreDatasource.openExisting(
            revisionStorePath(dir.path),
          );
          try {
            final reopened = BitcoinSpendGate(
              documentsDirectory: dir.path,
              revisions: revisions,
              catalog: SingleWalletCatalog(descriptor),
            );
            expect(
              await reopened.check(descriptor.key),
              expected,
              reason:
                  'Only a positive confirmed input conflict settles absent T',
            );
          } finally {
            revisions.close();
          }
        }

        // This is separate from receipt/input SQL assertions: on baseline it
        // exposes the wallet-wide refusal even after R actually confirmed.
        await assertReopened();
        expect(await stores.spendGate.check(descriptor.key), expected);
        await stores.close();
        stores = openStores();
        expect(await stores.spendGate.check(descriptor.key), expected);
        await assertReopened();
        if (ready) {
          final wallet = _Wallet.open(path);
          final recipient = wallet.wallet
              .peekAddress(keychain: bdk.KeychainKind.external_, index: 2)
              .address;
          final address = recipient.toString();
          recipient.dispose();
          wallet.close();
          for (var run = 0; run < 2; run++) {
            final built = await stores.spend.build(
              descriptor.key,
              initial.revision!.generation,
              BitcoinSpendRequest(
                recipients: [SpendRecipient(address, amountSat: 1000)],
                fee: SpendAbsoluteFee(1000),
                selected: [independent],
                selectedOnly: true,
              ),
            );
            expect(built, isA<Ok<UnsignedSpend, SyncFailure>>());
            expect((built as Ok<UnsignedSpend, SyncFailure>).value.inputs, [
              independent,
            ]);
            await assertReopened();
            await stores.close();
            stores = openStores();
          }
        }
      });
    }

    for (final visible in [true, false]) {
      test('chained send diagnostic: broadcast visible=$visible', () async {
        await fixture.load('S10-no-change', 0);
        completed(await sync.execute(descriptor));
        final revisions = RevisionStoreDatasource.openForeground(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        final writer = NativeWalletWriterRepository(
          revisions: revisions,
          reader: SqliteWalletRevisionReader(revisions),
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
        );
        final reader = WalletSnapshotReader(
          documentsDirectory: dir.path,
          readiness: PersistedWalletReadiness(revisions),
          requiredSchemaVersion: writerSchemaVersion,
          revisions: SqliteWalletRevisionReader(revisions),
          liquidAdmission: writer,
        );
        Future<WalletReadSnapshot<bdk.Wallet>> read() async =>
            switch (await reader.bitcoin(descriptor)) {
              Ok(:final value) => value,
              Err(:final failure) => throw StateError('$failure'),
            };
        final mnemonic = bdk.Mnemonic.fromString(mnemonic: _testMnemonic);
        final secret = bdk.DescriptorSecretKey(
          networkKind: bdk.NetworkKind.test,
          mnemonic: mnemonic,
          password: null,
        );
        addTearDown(mnemonic.dispose);
        addTearDown(secret.dispose);
        final signers = [
          for (final keychain in [
            bdk.KeychainKind.external_,
            bdk.KeychainKind.internal,
          ])
            bdk.SignersContainer.fromDescriptor(
              descriptor: bdk.Descriptor.newBip84(
                secretKey: secret,
                keychainKind: keychain,
                networkKind: bdk.NetworkKind.test,
              ),
            ),
        ];
        for (final signer in signers) {
          addTearDown(signer.dispose);
        }
        bdk.Transaction build(bdk.Wallet wallet, {int sats = 10000}) {
          final recipient = bdk.Script(
            rawOutputScript: Uint8List.fromList([
              0,
              20,
              ...List.filled(20, 0xab),
            ]),
          );
          final psbt = bdk.TxBuilder()
              .addRecipient(
                script: recipient,
                amount: bdk.Amount.fromSat(satoshi: sats),
              )
              .feeAbsolute(feeAmount: bdk.Amount.fromSat(satoshi: 1000))
              .finish(wallet: wallet);
          try {
            expect(
              wallet.signWithSigners(
                psbt: psbt,
                signers: signers,
                signOptions: null,
              ),
              isTrue,
            );
            return psbt.extractTx();
          } finally {
            psbt.dispose();
            recipient.dispose();
          }
        }

        Set<(String, int)> inputs(bdk.Transaction tx) => {
          for (final input in tx.input())
            (input.previousOutput.txid.toString(), input.previousOutput.vout),
        };
        String change(bdk.Transaction tx, bdk.Wallet wallet) => _hex(
          tx
              .output()
              .singleWhere((o) => wallet.isMine(script: o.scriptPubkey))
              .scriptPubkey
              .toBytes(),
        );

        final before = await read();
        final a = build(before.wallet);
        addTearDown(a.dispose);
        final aId = a.computeTxid().toString();
        final aInputs = inputs(a);
        final aChange = change(a, before.wallet);
        expect(aInputs, hasLength(1));
        await fixture.exposeBroadcasts(visible);
        final client = bdk.ElectrumClient(
          url: fixture.url,
          socks5: null,
          timeout: 5,
          retry: 0,
          validateDomain: false,
        );
        final gate = BitcoinSpendGate(
          documentsDirectory: dir.path,
          revisions: revisions,
          catalog: SingleWalletCatalog(descriptor),
        );
        final admitted = await gate.acquire(descriptor.key);
        expect(admitted, isA<BitcoinSpendAdmission>());
        final admission = admitted as BitcoinSpendAdmission;
        try {
          expect(client.transactionBroadcast(tx: a).toString(), aId);
          expect(admission.accepted(aId).durable, isTrue);
        } finally {
          admission.close();
          client.dispose();
        }
        // A real unrelated checkpoint update forces revision publication even
        // when the accepted broadcast is missing from script histories.
        await fixture.advanceTip();
        final completion = completed(await sync.execute(descriptor));
        final after = await read();
        expect(after.revision.revision, greaterThan(before.revision.revision));
        expect(after.revision, completion.revision);
        expect(after.stale, isFalse);
        expect(identical(after.wallet, before.wallet), isFalse);
        final canonical = after.wallet.getTx(
          txid: bdk.Txid.fromString(hex: aId),
        );
        expect(canonical != null, visible);
        if (!visible) {
          expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
          // Restart reads durable state, not a Cubit flag. No second build is
          // admitted until a subsequent successful pass observes the payment.
          final restartedRevisions = RevisionStoreDatasource.openExisting(
            revisionStorePath(dir.path),
          );
          final restarted = BitcoinSpendGate(
            documentsDirectory: dir.path,
            revisions: restartedRevisions,
            catalog: SingleWalletCatalog(descriptor),
          );
          expect(
            await restarted.check(descriptor.key),
            BitcoinSpendStatus.pending,
          );
          restartedRevisions.close();
          await fixture.exposeBroadcasts(true);
          completed(await sync.execute(descriptor));
        }
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.ready);
        final spending = await read();
        final b = build(spending.wallet);
        addTearDown(b.dispose);
        final overlap = inputs(b).intersection(aInputs);
        // Only synthetic booleans/counts: no production wallet data.
        print(
          'CHAINED visible=$visible canonical=${canonical != null} '
          'revisionAdvanced=true fresh=${!after.stale} '
          'overlap=${overlap.length} '
          'spendsChange=${inputs(b).any((i) => i.$1 == aId)} '
          'distinctChange=${change(b, spending.wallet) != aChange}',
        );
        expect(
          overlap,
          isEmpty,
          reason: 'An accepted own broadcast must protect its inputs',
        );
        if (visible) {
          expect(inputs(b).any((i) => i.$1 == aId), isTrue);
          expect(change(b, spending.wallet), isNot(aChange));
        }
        // Later canonical loss must restore the durable barrier, including if
        // the new endpoint omits a previously observed transaction.
        await fixture.exposeBroadcasts(false);
        completed(await sync.execute(descriptor));
        // The native wallet would now spend the payment's input again: only
        // the gate stands between an endpoint's omission and a chained spend.
        final withheld = await read();
        final again = build(withheld.wallet);
        final c = build(withheld.wallet, sats: 11000);
        final d = build(withheld.wallet, sats: 12000);
        for (final tx in [again, c, d]) {
          addTearDown(tx.dispose);
          expect(inputs(tx).intersection(aInputs), isNotEmpty);
        }
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
        expect(await gate.acquire(descriptor.key), isA<BitcoinSpendRefused>());
        // Repetition, another endpoint and a discovery scan prove nothing more.
        completed(await sync.execute(descriptor));
        final fallback = foregroundSync(
          dir.path,
          FixtureConnections(['tcp://127.0.0.1:1', fixture.url]),
        );
        completed(await fallback.execute(descriptor));
        completed(await sync.execute(descriptor, discover: true));
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);

        bool settled(String txid) {
          final store = SpendGateStoreDatasource.openExisting(
            spendGateStorePath(dir.path),
          );
          try {
            expect(store.tracked(descriptor), contains(txid));
            return store.isObserved(descriptor.key, txid);
          } finally {
            store.close();
          }
        }

        // Seeing the payment again lifts the barrier; it is then replaced.
        // BDK timestamps in seconds: a sighting must postdate the eviction.
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        await fixture.exposeBroadcasts(true);
        completed(await sync.execute(descriptor));
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.ready);
        final cId = c.computeTxid().toString();
        final dId = d.computeTxid().toString();
        final rival = bdk.ElectrumClient(
          url: fixture.url,
          socks5: null,
          timeout: 5,
          retry: 0,
          validateDomain: false,
        );
        addTearDown(rival.dispose);
        final replacing = await gate.acquire(descriptor.key);
        try {
          await fixture.dropBroadcasts();
          await fixture.exposeBroadcasts(true);
          expect(rival.transactionBroadcast(tx: c).toString(), cId);
          expect(
            (replacing as BitcoinSpendAdmission).accepted(cId).durable,
            isTrue,
          );
        } finally {
          if (replacing case final BitcoinSpendAdmission lease) lease.close();
        }
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
        // An observed but unconfirmed replacement does not settle the absent
        // predecessor, so ordinary spends and another fee bump stay blocked.
        completed(await sync.execute(descriptor));
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
        expect(
          await gate.check(descriptor.key, replacing: cId),
          BitcoinSpendStatus.pending,
        );
        expect(settled(aId), isFalse);
        expect(settled(cId), isTrue);
        // The conflict is no longer seen: protection of both is reinstated.
        await fixture.exposeBroadcasts(false);
        completed(await sync.execute(descriptor));
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
        expect(settled(aId), isFalse);
        expect(settled(cId), isFalse);

        // A discovery scan carries no eviction delta: a confirmed conflict
        // from another device still settles both.
        expect(rival.transactionBroadcast(tx: d).toString(), dId);
        await fixture.confirmBroadcast(dId);
        completed(await sync.execute(descriptor, discover: true));
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.ready);
        expect(settled(aId), isTrue);
        expect(settled(cId), isTrue);
        // Its block is reorganized away: an unconfirmed foreign conflict
        // settles nothing.
        await fixture.reorgTip();
        completed(await sync.execute(descriptor));
        expect(await gate.check(descriptor.key), BitcoinSpendStatus.pending);
        expect(settled(aId), isFalse);
      });
    }

    // Discovery reports spend evidence from the complete final observation,
    // not from FULL's transient view.
    for (final scenario in [
      'revealedOnly',
      'fullOnly',
      'neither',
      'revealedFails',
    ]) {
      test('discovery spend evidence: broadcast seen $scenario', () async {
        await fixture.load('S10-no-change', 0);
        completed(await sync.execute(descriptor));
        final revisions = RevisionStoreDatasource.openForeground(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        final writer = NativeWalletWriterRepository(
          revisions: revisions,
          reader: SqliteWalletRevisionReader(revisions),
          documentsDirectory: dir.path,
          catalog: SingleWalletCatalog(descriptor),
          reservedAddresses: NoReservedAddresses(),
        );
        final reader = WalletSnapshotReader(
          documentsDirectory: dir.path,
          readiness: PersistedWalletReadiness(revisions),
          requiredSchemaVersion: writerSchemaVersion,
          revisions: SqliteWalletRevisionReader(revisions),
          liquidAdmission: writer,
        );
        Future<WalletReadSnapshot<bdk.Wallet>> read() async =>
            switch (await reader.bitcoin(descriptor)) {
              Ok(:final value) => value,
              Err(:final failure) => throw StateError('$failure'),
            };
        final mnemonic = bdk.Mnemonic.fromString(mnemonic: _testMnemonic);
        final secret = bdk.DescriptorSecretKey(
          networkKind: bdk.NetworkKind.test,
          mnemonic: mnemonic,
          password: null,
        );
        addTearDown(mnemonic.dispose);
        addTearDown(secret.dispose);
        final signers = [
          for (final keychain in [
            bdk.KeychainKind.external_,
            bdk.KeychainKind.internal,
          ])
            bdk.SignersContainer.fromDescriptor(
              descriptor: bdk.Descriptor.newBip84(
                secretKey: secret,
                keychainKind: keychain,
                networkKind: bdk.NetworkKind.test,
              ),
            ),
        ];
        for (final signer in signers) {
          addTearDown(signer.dispose);
        }
        final before = await read();
        final recipient = bdk.Script(
          rawOutputScript: Uint8List.fromList([
            0,
            20,
            ...List.filled(20, 0xab),
          ]),
        );
        addTearDown(recipient.dispose);
        final psbt = bdk.TxBuilder()
            .addRecipient(
              script: recipient,
              amount: bdk.Amount.fromSat(satoshi: 10000),
            )
            .feeAbsolute(feeAmount: bdk.Amount.fromSat(satoshi: 1000))
            .finish(wallet: before.wallet);
        addTearDown(psbt.dispose);
        expect(
          before.wallet.signWithSigners(
            psbt: psbt,
            signers: signers,
            signOptions: null,
          ),
          isTrue,
        );
        final a = psbt.extractTx();
        addTearDown(a.dispose);
        final aId = a.computeTxid().toString();
        await fixture.exposeBroadcasts(
          scenario == 'fullOnly' || scenario == 'revealedFails',
        );
        final client = bdk.ElectrumClient(
          url: fixture.url,
          socks5: null,
          timeout: 5,
          retry: 0,
          validateDomain: false,
        );
        final gate = BitcoinSpendGate(
          documentsDirectory: dir.path,
          revisions: revisions,
          catalog: SingleWalletCatalog(descriptor),
        );
        final admission =
            await gate.acquire(descriptor.key) as BitcoinSpendAdmission;
        try {
          expect(client.transactionBroadcast(tx: a).toString(), aId);
          expect(admission.accepted(aId).durable, isTrue);
        } finally {
          admission.close();
          client.dispose();
        }
        await fixture.advanceTip();
        switch (scenario) {
          case 'revealedOnly':
            await fixture.replaceMempoolAfterScans(1, [aId]);
          case 'fullOnly':
            await fixture.replaceMempoolAfterScans(1, []);
        }
        final failRevealed = scenario == 'revealedFails';
        final connection = _PausedFixtureConnection(fixture.url);
        final engine = foregroundSync(dir.path, connection);
        final pause = failRevealed
            ? await fixture.pauseNextHistory(scan: 2)
            : null;
        final fetching = engine.execute(descriptor, discover: true);
        if (pause != null) {
          try {
            await pause.reached.timeout(const Duration(seconds: 5));
            await fixture.failHistoriesAfter(0);
          } finally {
            await pause.resume();
          }
        }
        final result = await fetching;
        if (failRevealed) {
          expect(result, isA<Err<SyncCompletion, SyncFailure>>());
          // The second fetch failed before any native mutation. Writer
          // admission records the failure, but there is no new native stamp.
          final after = await read();
          expect(after.stale, isTrue);
          expect(after.revision, before.revision);
          expect(
            after.wallet.getTx(txid: bdk.Txid.fromString(hex: aId)),
            isNull,
          );
          // No evidence from the first update leaked through the failed pass.
          expect(
            await gate.check(descriptor.key),
            BitcoinSpendStatus.unavailable,
          );
          // A later complete pass recovers.
          await fixture.failHistoriesAfter(null);
          completed(await sync.execute(descriptor, discover: true));
          expect(await gate.check(descriptor.key), BitcoinSpendStatus.ready);
          return;
        }
        completed(result);
        final after = await read();
        final canonical =
            after.wallet.getTx(txid: bdk.Txid.fromString(hex: aId)) != null;
        final expected = scenario == 'revealedOnly';
        expect(canonical, expected);
        if (scenario == 'fullOnly') {
          final transient = _mempoolTimes(path, aId);
          expect(
            transient.seen,
            isNotNull,
            reason: 'FULL must actually see it',
          );
          expect(transient.evicted, transient.seen);
        }
        expect(
          await gate.check(descriptor.key),
          expected ? BitcoinSpendStatus.ready : BitcoinSpendStatus.pending,
        );
      });
    }

    test('unchanged revealed scripts preserve revision; changed scripts advance it', () async {
      await fixture.load('S10-no-change', 0);
      final initial = completed(await sync.execute(descriptor));
      final unchanged = completed(await sync.execute(descriptor));
      expect(unchanged.mode, SyncMode.revealedScripts);
      expect(unchanged.revision, initial.revision);
      await fixture.load('S5-incoming-older-revealed', 1);
      final changed = completed(await sync.execute(descriptor));
      expect(changed.mode, SyncMode.revealedScripts);
      expect(
        changed.revision?.revision,
        greaterThan(initial.revision?.revision ?? 0),
      );
      final revisions = RevisionStoreDatasource.openForeground(
        revisionStorePath(dir.path),
      );
      try {
        final result = await SqliteWalletRevisionReader(revisions)
            .read(descriptor.key);
        expect(result, isA<Ok<WalletRevisionState, SyncFailure>>());
        final state = (result as Ok<WalletRevisionState, SyncFailure>).value;
        expect(state.stamp, changed.revision);
        expect(state.syncFailed, isFalse);
      } finally {
        revisions.close();
      }
    });

    test('incoming payments are collected only on request', () async {
      await fixture.load(electrumFixtureScenarios.first, 0);
      expect(completed(await sync.execute(descriptor)).incomingTxids, isNull);
      expect(
        completed(await sync.execute(descriptor, collectIncoming: true))
            .incomingTxids,
        isNotNull,
      );
    });

    test('successful sync publishes an initialized durable revision', () async {
      await fixture.load(electrumFixtureScenarios.first, 0);
      completed(await sync.execute(descriptor));
      final revisions = RevisionStoreDatasource.openForeground(
        revisionStorePath(dir.path),
      );
      try {
        final state = (await SqliteWalletRevisionReader(
          revisions,
        ).read(descriptor.key) as Ok<WalletRevisionState, SyncFailure>).value;
        expect(state.lifecycle, WalletLifecycle.active);
        expect(state.initializedSchema, writerSchemaVersion);
        expect(state.stamp.revision, 2);
      } finally {
        revisions.close();
      }
    });

    test(
      'missing native store is not created or recorded as a failed sync',
      () async {
        await fixture.load('S10-no-change', 0);
        final before = completed(await sync.execute(descriptor));
        final revisions = RevisionStoreDatasource.openExisting(
          revisionStorePath(dir.path),
        );
        addTearDown(revisions.close);
        File(path).deleteSync();
        final result = await sync.execute(descriptor);
        expect(
          result,
          isA<Err<SyncCompletion, SyncFailure>>().having(
            (result) => result.failure,
            'failure',
            isA<SyncNotFoundFailure>(),
          ),
        );
        expect(File(path).existsSync(), isFalse);
        final after = revisions.record(descriptor.key);
        expect(after?.state.stamp, before.revision);
        expect(after?.state.syncFailed, isFalse);
        expect(after?.intent, isNull);
      },
    );

    test('corrupted prefill sidecar does not change sync outcome', () async {
      await fixture.load('S1-reorg-reconfirmed', 0);
      completed(await sync.execute(descriptor));
      File(ElectrumCacheDatasource.pathFor(path))
          .writeAsStringSync('bad cache');
      final phase = await fixture.load('S1-reorg-reconfirmed', 1);
      completed(await sync.execute(descriptor));
      final reopened = _Wallet.open(path);
      expect(_observe(reopened.wallet, phase.ids), phase.truth);
      reopened.close();
    });

    group('targeted pass', () {
      late Map<String, String> scripts;
      setUpAll(() => scripts = _walletScripts());

      /// The foreign script the fixture serves for no wallet index.
      final foreign = '0014${'ab' * 20}';

      Outpoint input(Map<String, String> ids) =>
          (txId: ids['T1'] ?? fail('missing T1'), vout: 0);

      /// Broadcasts [raw] and returns its txid. Nothing is served in a script
      /// history until the fixture is told to expose broadcasts.
      Future<String> broadcast(List<int> raw) async {
        final client = bdk.ElectrumClient(
          url: fixture.url,
          socks5: null,
          timeout: 5,
          retry: 0,
          validateDomain: false,
        );
        final tx = bdk.Transaction(transactionBytes: Uint8List.fromList(raw));
        try {
          final id = client.transactionBroadcast(tx: tx);
          try {
            return id.toString();
          } finally {
            id.dispose();
          }
        } finally {
          tx.dispose();
          client.dispose();
        }
      }

      test(
        'covers the indices a target pays and reports it confirmed',
        () async {
          // The initial scan runs before T2 is mined, so this pass is the one
          // that brings it and proves it.
          await fixture.load('S5-incoming-older-revealed', 0);
          completed(await sync.execute(descriptor));
          final phase = await fixture.load('S5-incoming-older-revealed', 1);
          await fixture.requests();
          final t2 = phase.ids['T2'] ?? fail('missing T2');

          final completion = completed(
            await sync.execute(
              descriptor,
              targets: [
                SyncTransactionTarget(
                  txid: t2,
                  outputScripts: [Uint8List.fromList(_bytes(scripts['ext1']!))],
                ),
              ],
            ),
          );

          expect(completion.mode, SyncMode.targeted);
          expect(completion.visibleTransactionIds, {t2});
          expect(completion.coveredTransactionIds, {t2});
          final requests = await fixture.requests();
          expect(
            requests.scriptHashes,
            {_scripthash(scripts['ext1']!)},
            reason: 'the server is asked about the one script the target pays',
          );
          expect(requests.fetchedTxids, {
            t2,
          }, reason: 'the target itself, never its prevouts');
          final reopened = _Wallet.open(path);
          try {
            expect(
              reopened.wallet.getTx(txid: bdk.Txid.fromString(hex: t2)),
              isNotNull,
              reason: 'the update is applied and persisted under the writer',
            );
          } finally {
            reopened.close();
          }
        },
      );

      test('covers the index that held a spent outpoint', () async {
        final phase = await fixture.load('S1-reorg-reconfirmed', 0);
        completed(await sync.execute(descriptor));
        final spend = _replacementSpend(path, input(phase.ids), 5000);
        final txid = await broadcast(spend);
        await fixture.exposeBroadcasts(true);
        await fixture.requests();

        final completion = completed(
          await sync.execute(
            descriptor,
            targets: [
              SyncTransactionTarget(
                txid: txid,
                spentOutpoints: [input(phase.ids)],
              ),
            ],
          ),
        );

        expect(completion.mode, SyncMode.targeted);
        expect(completion.coveredTransactionIds, {txid});
        expect(completion.visibleTransactionIds, {
          txid,
        }, reason: 'this pass brought a fresh last-seen stamp for it');
        final requests = await fixture.requests();
        expect(
          requests.scriptHashes,
          {_scripthash(scripts['ext0']!)},
          reason:
              'the target pays no wallet script: its spent outpoint names '
              'the only index to cover',
        );
        expect(requests.fetchedTxids, {txid});
      });

      test(
        'a fresh mempool sighting survives wallet graph deduplication',
        () async {
          final phase = await fixture.load('S1-reorg-reconfirmed', 0);
          completed(await sync.execute(descriptor));
          final outpoint = input(phase.ids);
          final raw = _replacementSpend(path, outpoint, 5000);
          final txid = await broadcast(raw);
          await fixture.exposeBroadcasts(true);

          // Give the existing observation a later timestamp so BDK does not
          // stage a lastSeen change on the next pass, regardless of timing.
          final stored = _Wallet.open(path);
          final tx = bdk.Transaction(transactionBytes: raw);
          try {
            stored.wallet.applyUnconfirmedTxs(
              unconfirmedTxs: [bdk.UnconfirmedTx(tx: tx, lastSeen: 0x7fffffff)],
            );
            stored.wallet.persist(persister: stored.persister);
          } finally {
            tx.dispose();
            stored.close();
          }

          final completion = completed(
            await sync.execute(
              descriptor,
              targets: [
                SyncTransactionTarget(txid: txid, spentOutpoints: [outpoint]),
              ],
            ),
          );

          expect(completion.coveredTransactionIds, {txid});
          expect(completion.visibleTransactionIds, {txid});

          // A later pass that does not list it cannot vouch for the
          // canonical transaction left by the newer stored observation.
          await fixture.dropBroadcasts();
          final omitted = completed(
            await sync.execute(
              descriptor,
              targets: [
                SyncTransactionTarget(txid: txid, spentOutpoints: [outpoint]),
              ],
            ),
          );
          expect(omitted.coveredTransactionIds, isEmpty);
          expect(omitted.visibleTransactionIds, isEmpty);
        },
      );

      group('and the spend guard', () {
        late ForegroundStores stores;
        late Outpoint outpoint;
        late String txid;

        Future<void> targetedPass(SyncTransactionTarget target) async =>
            completed(await sync.execute(descriptor, targets: [target]));

        /// A pass over the tracked spend's own input.
        SyncTransactionTarget own() =>
            SyncTransactionTarget(txid: txid, spentOutpoints: [outpoint]);

        Future<BitcoinSpendStatus> status() =>
            stores.spendGate.check(descriptor.key);

        // One unconfirmed spend broadcast through the wallet's own spend path,
        // which is what records it for the guard, and served by the server.
        setUp(() async {
          final phase = await fixture.load('S1-reorg-reconfirmed', 0);
          final initial = completed(await sync.execute(descriptor));
          outpoint = input(phase.ids);
          stores = openForeground(
            documentsDirectory: dir.path,
            catalog: SingleWalletCatalog(descriptor),
            reservedAddresses: NoReservedAddresses(),
            freezes: MemoryFreezeStore(),
            inputReservations: _NoInputReservations(),
            connections: connections,
          );
          addTearDown(() => stores.close());
          final receipt = await stores.spend.broadcast(
            signedForGeneration(
              key: descriptor.key,
              generation:
                  initial.revision?.generation ?? fail('missing revision'),
              transaction: SignedBitcoinTransaction(
                _replacementSpend(path, outpoint, 5000),
              ),
            ),
          );
          txid = switch (receipt) {
            Ok(:final value) => value.txid,
            Err(:final failure) => fail('broadcast: ${failure.logCode}'),
          };
          await fixture.exposeBroadcasts(true);
          expect(await status(), BitcoinSpendStatus.pending);
        });

        test('a pass that sees the tracked spend admits spending', () async {
          await targetedPass(own());
          expect(await status(), BitcoinSpendStatus.ready);
        });

        test(
          'a failed whole-wallet fetch withdraws prior spend evidence',
          () async {
            final before = completed(await sync.execute(descriptor));
            expect(await status(), BitcoinSpendStatus.ready);
            final revisions = RevisionStoreDatasource.openExisting(
              revisionStorePath(dir.path),
            );
            addTearDown(revisions.close);
            final gate = SpendGateStoreDatasource.openExisting(
              spendGateStorePath(dir.path),
            );
            addTearDown(gate.close);
            expect(gate.isObserved(descriptor.key, txid), isTrue);
            await fixture.failHistoriesAfter(0);
            try {
              expect(
                await sync.execute(descriptor),
                isA<Err<SyncCompletion, SyncFailure>>().having(
                  (result) => result.failure,
                  'failure',
                  isA<SyncConnectionFailure>(),
                ),
              );
              final failed = revisions.record(descriptor.key);
              expect(failed?.intent, isNull);
              expect(failed?.state.stamp, before.revision);
              expect(failed?.state.syncFailed, isTrue);
              expect(gate.isObserved(descriptor.key, txid), isFalse);
              expect(await status(), BitcoinSpendStatus.unavailable);
            } finally {
              await fixture.failHistoriesAfter(null);
            }
            await fixture.confirmBroadcast(txid);
            completed(await sync.execute(descriptor));
            expect(await status(), BitcoinSpendStatus.ready);
          },
        );

        for (final scenario in ['released', 'exhausted', 'finish']) {
          test(
            'revision contention during $scenario does not replay native apply',
            () async {
              final before =
                  completed(await sync.execute(descriptor)).revision ??
                  fail('missing revision');
              expect(await status(), BitcoinSpendStatus.ready);
              final metadata = revisionStorePath(dir.path);
              final revisions = RevisionStoreDatasource.openExisting(metadata);
              addTearDown(revisions.close);
              final reader = SqliteWalletRevisionReader(revisions);
              addTearDown(reader.close);
              final writer = WriterSession.worker(
                documentsDirectory: dir.path,
                revisions: revisions,
                reader: reader,
                sessions: SdkWriteSessions(dir.path),
                descriptor: descriptor,
                diagnostics: (_, _) {},
                leaseScope: LeaseScope.compute,
              );
              final gate = SpendGateStoreDatasource.openExisting(
                spendGateStorePath(dir.path),
              );
              addTearDown(gate.close);
              expect(gate.isObserved(descriptor.key, txid), isTrue);
              await fixture.advanceTip();
              final client = BdkElectrumDatasource.connect(
                WalletConnection(
                  url: fixture.url,
                  timeout: const Duration(seconds: 5),
                  retry: 0,
                  stopGap: 20,
                  validateDomain: false,
                ),
              );
              addTearDown(client.dispose);
              final source = _Wallet.open(path);
              final bdk.Update update;
              try {
                update = client.syncRevealedScripts(
                  source.wallet,
                  batchSize: 50,
                );
              } finally {
                source.close();
              }
              addTearDown(update.dispose);
              final blocker = sqlite3.open(metadata);
              addTearDown(blocker.close);
              var persists = 0;
              var intents = 0;
              revisions.onPendingWrite = (_) => intents++;
              if (scenario != 'finish') blocker.execute('BEGIN IMMEDIATE');
              final passing = writer.sync(
                descriptor.key,
                expectedGeneration: before.generation,
                operation: _ApplyFixtureUpdate(() {
                  expect(
                    revisions.record(descriptor.key)?.intent,
                    WriteIntent.sync,
                  );
                  final store = _Wallet.open(path);
                  try {
                    store.wallet.applyUpdate(update: update);
                    expect(
                      store.wallet.persist(persister: store.persister),
                      isTrue,
                    );
                    persists++;
                  } finally {
                    store.close();
                  }
                  if (scenario == 'finish') blocker.execute('BEGIN IMMEDIATE');
                }),
              );
              if (scenario == 'released') {
                // The same isolate cannot release this holder until the writer
                // yields after the first busy INSERT.
                await Future<void>.delayed(const Duration(milliseconds: 100));
                expect(persists, 0);
                expect(intents, 0);
                expect(revisions.record(descriptor.key)?.intent, isNull);
                blocker.execute('ROLLBACK');
              }
              final result = await passing;
              if (scenario != 'released') blocker.execute('ROLLBACK');
              expect(gate.tracked(descriptor), [txid]);
              expect(gate.isObserved(descriptor.key, txid), isFalse);
              final after = revisions.record(descriptor.key);
              if (scenario == 'released') {
                expect(result, isA<Ok<WriterOutcome, SyncFailure>>());
                expect(after?.state.stamp.revision, before.revision + 1);
                expect(after?.intent, isNull);
                expect(intents, 1);
                expect(persists, 1);
                return;
              }
              expect(
                result,
                isA<Err<WriterOutcome, SyncFailure>>().having(
                  (result) => result.failure,
                  'failure',
                  isA<SyncBusyFailure>(),
                ),
              );
              expect(after?.state.stamp, before);
              if (scenario == 'exhausted') {
                expect(after?.intent, isNull);
                expect(intents, 0);
                expect(persists, 0);
                return;
              }
              expect(after?.intent, WriteIntent.sync);
              expect(persists, 1);
              expect(await status(), isNot(BitcoinSpendStatus.ready));
              final recovered = await writer.prepareSync(
                descriptor.key,
                expectedGeneration: before.generation,
                reconcile: true,
                prepare: (_, record) async => record,
              );
              expect(recovered, isA<Ok<RevisionRecord, SyncFailure>>());
              expect(revisions.record(descriptor.key)?.intent, isNull);
              expect(
                revisions.record(descriptor.key)?.state.stamp.revision,
                before.revision + 1,
              );
              expect(persists, 1);
              expect(gate.isObserved(descriptor.key, txid), isFalse);
            },
          );
        }

        test('a failed native open invalidates prior spend evidence', () async {
          final before = completed(await sync.execute(descriptor));
          expect(await status(), BitcoinSpendStatus.ready);
          final revisions = RevisionStoreDatasource.openExisting(
            revisionStorePath(dir.path),
          );
          addTearDown(revisions.close);
          final gate = SpendGateStoreDatasource.openExisting(
            spendGateStorePath(dir.path),
          );
          addTearDown(gate.close);
          expect(gate.isObserved(descriptor.key, txid), isTrue);
          await fixture.requests();

          // Keep the installed wallet path and revision intact, but make the
          // BDK persister fail to load its SQLite database.
          const corrupt = 'not a SQLite wallet';
          File(path).writeAsStringSync(corrupt, flush: true);
          expect(
            await sync.execute(descriptor),
            isA<Err<SyncCompletion, SyncFailure>>().having(
              (result) => result.failure,
              'failure',
              isA<SyncStorageFailure>(),
            ),
          );
          final failed = revisions.record(descriptor.key);
          expect(failed?.intent, isNull);
          expect(failed?.state.lifecycle, WalletLifecycle.active);
          expect(failed?.state.stamp, before.revision);
          expect(failed?.state.syncFailed, isTrue);
          expect(gate.tracked(descriptor), contains(txid));
          expect(gate.isObserved(descriptor.key, txid), isFalse);
          expect(await status(), isNot(BitcoinSpendStatus.ready));
          expect(File(path).readAsStringSync(), corrupt);
          expect(
            (await fixture.requests()).counts,
            isNot(contains('blockchain.scripthash.get_history')),
          );
        });

        test('a pass over other scripts keeps the spend observed', () async {
          completed(await sync.execute(descriptor));
          expect(await status(), BitcoinSpendStatus.ready);

          await targetedPass(
            SyncTransactionTarget(
              txid: '11' * 32,
              outputScripts: [
                Uint8List.fromList(
                  _bytes(scripts['ext1'] ?? fail('missing ext1')),
                ),
              ],
            ),
          );

          expect(await status(), BitcoinSpendStatus.ready);
        });

        test('a pass whose server no longer lists the spend blocks', () async {
          completed(await sync.execute(descriptor));
          expect(await status(), BitcoinSpendStatus.ready);
          await fixture.exposeBroadcasts(false);

          await targetedPass(own());

          expect(await status(), BitcoinSpendStatus.pending);
        });

        test('a pass over the spend\'s script for another target blocks when '
            'the server no longer lists the spend', () async {
          completed(await sync.execute(descriptor));
          expect(await status(), BitcoinSpendStatus.ready);
          await fixture.exposeBroadcasts(false);

          await targetedPass(
            SyncTransactionTarget(txid: '22' * 32, spentOutpoints: [outpoint]),
          );

          expect(await status(), BitcoinSpendStatus.pending);
        });

        test('a pass that leaves the spend out of the wallet blocks', () async {
          completed(await sync.execute(descriptor));
          expect(await status(), BitcoinSpendStatus.ready);
          // Evicted natively, newer than any sighting a pass can bring.
          final stored = _Wallet.open(path);
          final id = bdk.Txid.fromString(hex: txid);
          try {
            stored.wallet.applyEvictedTxs(
              evictedTxs: [bdk.EvictedTx(txid: id, evictedAt: 0x7fffffff)],
            );
            stored.wallet.persist(persister: stored.persister);
            expect(stored.wallet.getTx(txid: id), isNull);
          } finally {
            id.dispose();
            stored.close();
          }

          await targetedPass(own());

          expect(await status(), BitcoinSpendStatus.pending);
        });
      });

      test('an observed mempool transaction excluded from the wallet stays unknown', () async {
        final phase = await fixture.load('S1-reorg-reconfirmed', 0);
        completed(await sync.execute(descriptor));
        final outpoint = input(phase.ids);
        final raw = _replacementSpend(path, outpoint, 5000);
        final txid = await broadcast(raw);
        await fixture.exposeBroadcasts(true);

        // Keep the native eviction newer than the existing observation and
        // the next pass, so the graph deduplicates the new sighting.
        final stored = _Wallet.open(path);
        final tx = bdk.Transaction(transactionBytes: raw);
        final id = bdk.Txid.fromString(hex: txid);
        try {
          stored.wallet.applyUnconfirmedTxs(
            unconfirmedTxs: [bdk.UnconfirmedTx(tx: tx, lastSeen: 0x7ffffffe)],
          );
          stored.wallet.applyEvictedTxs(
            evictedTxs: [bdk.EvictedTx(txid: id, evictedAt: 0x7fffffff)],
          );
          stored.wallet.persist(persister: stored.persister);
          expect(stored.wallet.getTx(txid: id), isNull);
        } finally {
          id.dispose();
          tx.dispose();
          stored.close();
        }

        final completion = completed(
          await sync.execute(
            descriptor,
            targets: [
              SyncTransactionTarget(txid: txid, spentOutpoints: [outpoint]),
            ],
          ),
        );

        expect(completion.coveredTransactionIds, isEmpty);
        expect(completion.visibleTransactionIds, isEmpty);
      });

      test(
        'an unrevealed lookahead script does not block other targets',
        () async {
          await fixture.load('S1-reorg-reconfirmed', 0);
          completed(await sync.execute(descriptor));
          await fixture.requests();
          final wallet = _Wallet.open(path);
          const keychain = bdk.KeychainKind.external_;
          try {
            final last = wallet.wallet.derivationIndex(keychain: keychain);
            expect(last, isNotNull);
            expect(last, lessThan(5));
            final script = bdk.Script(
              rawOutputScript: Uint8List.fromList(_bytes(scripts['ext5']!)),
            );
            try {
              expect(wallet.wallet.derivationOfSpk(spk: script)?.index, 5);
            } finally {
              script.dispose();
            }
          } finally {
            wallet.close();
          }

          final knownId = '11' * 32;
          final unrevealedId = '22' * 32;
          final completion = completed(
            await sync.execute(
              descriptor,
              targets: [
                SyncTransactionTarget(
                  txid: knownId,
                  outputScripts: [Uint8List.fromList(_bytes(scripts['ext0']!))],
                ),
                SyncTransactionTarget(
                  txid: unrevealedId,
                  outputScripts: [Uint8List.fromList(_bytes(scripts['ext5']!))],
                ),
              ],
            ),
          );

          expect(completion.coveredTransactionIds, {knownId});
          expect(completion.visibleTransactionIds, isEmpty);
          expect((await fixture.requests()).scriptHashes, {
            _scripthash(scripts['ext0']!),
          });
        },
      );

      test('a covered eviction proves the target absent', () async {
        final phase = await fixture.load('S1-reorg-reconfirmed', 0);
        completed(await sync.execute(descriptor));
        final spend = _replacementSpend(path, input(phase.ids), 5000);
        final txid = await broadcast(spend);
        await fixture.exposeBroadcasts(true);
        final target = SyncTransactionTarget(
          txid: txid,
          spentOutpoints: [input(phase.ids)],
        );
        expect(
          completed(await sync.execute(descriptor, targets: [target]))
              .visibleTransactionIds,
          {txid},
        );

        // The queried history no longer lists the expected transaction, so
        // BDK evicts it from the canonical graph in this pass.
        await fixture.dropBroadcasts();
        final again = completed(
          await sync.execute(descriptor, targets: [target]),
        );
        expect(again.coveredTransactionIds, {txid});
        expect(
          again.visibleTransactionIds,
          isEmpty,
          reason: 'the queried history led to an eviction, not a stale read',
        );
      });

      test('a fresh confirmation proves a target visible', () async {
        final phase = await fixture.load('S1-reorg-reconfirmed', 0);
        completed(await sync.execute(descriptor));
        final txid = await broadcast(
          _replacementSpend(path, input(phase.ids), 5000),
        );
        await fixture.confirmBroadcast(txid);
        final target = SyncTransactionTarget(
          txid: txid,
          spentOutpoints: [input(phase.ids)],
        );

        expect(
          completed(await sync.execute(descriptor, targets: [target]))
              .visibleTransactionIds,
          {txid},
        );

        // Two empty blocks replace the tip: its confirmation is gone and
        // nothing in this pass vouches for it.
        await fixture.reorgTip();
        expect(
          completed(await sync.execute(descriptor, targets: [target]))
              .visibleTransactionIds,
          isEmpty,
        );
      });

      test(
        'a listed transaction without a verified anchor stays unknown',
        () async {
          final phase = await fixture.load('S1-reorg-reconfirmed', 0);
          completed(await sync.execute(descriptor));
          final outpoint = input(phase.ids);
          final txid = await broadcast(_replacementSpend(path, outpoint, 5000));
          await fixture.confirmBroadcast(txid, validAnchor: false);
          await fixture.requests();

          final completion = completed(
            await sync.execute(
              descriptor,
              targets: [
                SyncTransactionTarget(txid: txid, spentOutpoints: [outpoint]),
              ],
            ),
          );

          final requests = await fixture.requests();
          expect(requests.fetchedTxids, {txid});
          expect(requests.counts['blockchain.transaction.get_merkle'], 1);
          expect(completion.coveredTransactionIds, isEmpty);
          expect(completion.visibleTransactionIds, isEmpty);
        },
      );

      test(
        'two observed conflicting spends do not prove either absent',
        () async {
          final phase = await fixture.load('S1-reorg-reconfirmed', 0);
          completed(await sync.execute(descriptor));
          final outpoint = input(phase.ids);
          final first = await broadcast(
            _replacementSpend(path, outpoint, 5000),
          );
          await fixture.exposeBroadcasts(true);
          final second = await broadcast(
            _replacementSpend(path, outpoint, 4000),
          );
          await fixture.exposeBroadcasts(true);
          await fixture.requests();

          final completion = completed(
            await sync.execute(
              descriptor,
              targets: [
                SyncTransactionTarget(txid: first, spentOutpoints: [outpoint]),
                SyncTransactionTarget(txid: second, spentOutpoints: [outpoint]),
              ],
            ),
          );

          expect((await fixture.requests()).fetchedTxids, {first, second});
          expect(completion.visibleTransactionIds, hasLength(1));
          expect(
            completion.coveredTransactionIds,
            completion.visibleTransactionIds,
            reason: 'the noncanonical but observed spend remains unknown',
          );
        },
      );

      test(
        'a targeted pass defers an installed wallet without marking it stale',
        () async {
          final phase = await fixture.load('S1-reorg-reconfirmed', 0);
          await fixture.requests();
          // The installed wallet starts before any scan.
          final installed = _Wallet.open(path);
          final checkpoint = installed.wallet.latestCheckpoint();
          try {
            expect(checkpoint.height, 0);
          } finally {
            checkpoint.hash.dispose();
            installed.close();
          }

          final revisions = RevisionStoreDatasource.openExisting(
            revisionStorePath(dir.path),
          );
          addTearDown(revisions.close);
          final reader = SqliteWalletRevisionReader(revisions);
          addTearDown(reader.close);
          final writer = NativeWalletWriterRepository(
            documentsDirectory: dir.path,
            revisions: revisions,
            reader: reader,
            catalog: SingleWalletCatalog(descriptor),
            reservedAddresses: NoReservedAddresses(),
          );
          final adopted = await writer.create(
            descriptor.key,
            expectedGeneration: 0,
            existingOnly: true,
          );
          expect(adopted, isA<Ok<WriterOutcome, SyncFailure>>());
          final before = revisions.record(descriptor.key)?.state.stamp;
          final result = await sync.execute(
            descriptor,
            targets: [
              SyncTransactionTarget(
                txid: phase.ids['T2'] ?? fail('missing T2'),
                outputScripts: [Uint8List.fromList(_bytes(scripts['ext1']!))],
              ),
            ],
          );

          expect(
            (result as Err<SyncCompletion, SyncFailure>).failure,
            isA<SyncInitialScanRequiredFailure>(),
          );
          final after = revisions.record(descriptor.key);
          expect(after?.state.stamp, before);
          expect(after?.state.syncFailed, isFalse);
          expect(after?.intent, isNull);
          final requests = await fixture.requests();
          expect(
            requests.counts.containsKey('blockchain.scripthash.get_history'),
            isFalse,
            reason: 'the preflight defers before any script history is asked',
          );
        },
      );

      test('a target this wallet owns nothing of proves nothing', () async {
        await fixture.load('S1-reorg-reconfirmed', 0);
        completed(await sync.execute(descriptor));
        await fixture.requests();

        final completion = completed(
          await sync.execute(
            descriptor,
            targets: [
              SyncTransactionTarget(
                txid: '11' * 32,
                outputScripts: [Uint8List.fromList(_bytes(foreign))],
                spentOutpoints: [(txId: '22' * 32, vout: 7)],
              ),
            ],
          ),
        );

        expect(
          completion.coveredTransactionIds,
          isNull,
          reason: 'a target this wallet owns nothing of is never covered',
        );
        expect(
          completion.visibleTransactionIds,
          isNull,
          reason: 'no covered script means neither presence nor absence',
        );
        final requests = await fixture.requests();
        expect(
          requests.counts.containsKey('blockchain.scripthash.get_history'),
          isFalse,
          reason: 'nothing this wallet owns was covered, so nothing is asked',
        );
      });

      test('covers only the targets that touch a wallet script', () async {
        await fixture.load('S5-incoming-older-revealed', 0);
        completed(await sync.execute(descriptor));
        final phase = await fixture.load('S5-incoming-older-revealed', 1);
        await fixture.requests();
        final t2 = phase.ids['T2'] ?? fail('missing T2');

        final completion = completed(
          await sync.execute(
            descriptor,
            targets: [
              SyncTransactionTarget(
                txid: t2,
                outputScripts: [Uint8List.fromList(_bytes(scripts['ext1']!))],
              ),
              SyncTransactionTarget(
                txid: '11' * 32,
                outputScripts: [Uint8List.fromList(_bytes(foreign))],
              ),
            ],
          ),
        );

        expect(
          completion.coveredTransactionIds,
          {t2},
          reason:
              'a covered target does not lend its coverage to an uncovered '
              'peer',
        );
        expect(completion.visibleTransactionIds, {t2});
        final requests = await fixture.requests();
        expect(requests.scriptHashes, {_scripthash(scripts['ext1']!)});
      });

      test('one owned script covers a candidate that also pays foreign '
          'outputs', () async {
        await fixture.load('S1-reorg-reconfirmed', 0);
        completed(await sync.execute(descriptor));
        await fixture.requests();
        const absent =
            '4444444444444444444444444444444444444444444444444444444444444444';
        final target = SyncTransactionTarget(
          txid: absent,
          outputScripts: [
            Uint8List.fromList(_bytes(scripts['ext1']!)),
            Uint8List.fromList(_bytes(foreign)),
          ],
        );

        final completion = completed(
          await sync.execute(descriptor, targets: [target]),
        );

        expect(
          completion.coveredTransactionIds,
          {absent},
          reason:
              'a proposal carries counterparty outputs the receiver owns no '
              'script of; one owned script still covers it',
        );
        expect(
          completion.visibleTransactionIds,
          isEmpty,
          reason: 'the covered target is absent from this pass',
        );
        final requests = await fixture.requests();
        expect(requests.scriptHashes, {_scripthash(scripts['ext1']!)});
      });

      test('a target joined before the pass starts is covered too', () async {
        final phase = await fixture.load('S5-incoming-older-revealed', 1);
        completed(await sync.execute(descriptor));
        await fixture.requests();
        final t1 = phase.ids['T1'] ?? fail('missing T1');
        final t2 = phase.ids['T2'] ?? fail('missing T2');

        // Both requests run in the same turn, before the pass yields and fixes
        // its covered scripts, so the second target joins the first.
        final first = sync.execute(
          descriptor,
          targets: [
            SyncTransactionTarget(
              txid: t1,
              outputScripts: [Uint8List.fromList(_bytes(scripts['ext0']!))],
            ),
          ],
        );
        final second = sync.execute(
          descriptor,
          targets: [
            SyncTransactionTarget(
              txid: t2,
              outputScripts: [Uint8List.fromList(_bytes(scripts['ext1']!))],
            ),
          ],
        );

        expect(completed(await first).coveredTransactionIds, {t1, t2});
        expect(completed(await second).coveredTransactionIds, {t1, t2});
        final requests = await fixture.requests();
        expect(requests.scriptHashes, {
          _scripthash(scripts['ext0']!),
          _scripthash(scripts['ext1']!),
        });
      });

      test('rejects a target that does not name a transaction', () {
        expect(() => SyncTransactionTarget(txid: ''), throwsArgumentError);
        expect(
          () => SyncTransactionTarget(txid: ' '),
          throwsArgumentError,
          reason: 'a blank id is not a transaction',
        );
        expect(
          () => SyncTransactionTarget(txid: '11' * 31),
          throwsArgumentError,
          reason: 'a short id is not a transaction',
        );
        expect(
          () => SyncTransactionTarget(txid: '${'11' * 32}00'),
          throwsArgumentError,
          reason: 'a long id is not a transaction',
        );
        expect(
          () => SyncTransactionTarget(txid: 'zz' * 32),
          throwsArgumentError,
          reason: 'a non-hex id is not a transaction',
        );
        expect(
          () => SyncTransactionTarget(
            txid: '11' * 32,
            spentOutpoints: [(txId: '22', vout: 0)],
          ),
          throwsArgumentError,
          reason: 'a malformed spent outpoint is rejected too',
        );
        expect(
          SyncTransactionTarget(
            txid: '11' * 32,
            spentOutpoints: [(txId: '22' * 32, vout: 0)],
          ).spentOutpoints,
          hasLength(1),
        );
      });

      test('rejects uppercase txids instead of normalizing them', () {
        // Native ids are lowercase and answers are keyed by the supplied id,
        // so an uppercase id names nothing rather than the same transaction.
        expect(
          () => SyncTransactionTarget(txid: 'AB' * 32),
          throwsArgumentError,
          reason: 'an uppercase target txid never matches the native id',
        );
        expect(
          () => SyncTransactionTarget(
            txid: '11' * 32,
            spentOutpoints: [(txId: 'CD' * 32, vout: 0)],
          ),
          throwsArgumentError,
          reason: 'an uppercase spent outpoint never matches either',
        );
      });
    });
  });

  group('a prefilled full scan matches the uncached app sync', () {
    for (final scenario in electrumFixtureScenarios) {
      test(scenario, () async {
        final uncached = await _run(fixture, scenario, cached: false);
        final cached = await _run(fixture, scenario, cached: true);

        expect(uncached.seen, uncached.truth, reason: 'reference path');
        expect(cached.seen, uncached.truth);
        // Privacy: the same scripts are queried, and no transaction the
        // uncached sync would not have downloaded.
        expect(cached.requests.scriptHashes, uncached.requests.scriptHashes);
        expect(
          uncached.requests.fetchedTxids.containsAll(
            cached.requests.fetchedTxids,
          ),
          isTrue,
        );
        expect(
          cached.requests.fetchedTxids.length,
          lessThan(uncached.requests.fetchedTxids.length),
        );
      });
    }
  });

  test('an unchanged wallet syncs without downloading transactions', () async {
    final cached = await _run(fixture, 'S10-no-change', cached: true);

    expect(cached.requests.counts['blockchain.transaction.get'], isNull);
    expect(cached.requests.counts['blockchain.transaction.get_merkle'], isNull);
  });

  group('sidecar', () {
    late Directory dir;
    late String path;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('wts_cache_sidecar_');
      path = '${dir.path}/w.sqlite';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Set<String> storedTxids() {
      final db = sqlite3.open(ElectrumCacheDatasource.pathFor(path));
      try {
        return {
          for (final row in db.select('SELECT txid FROM parent_transaction'))
            row['txid'] as String,
        };
      } finally {
        db.close();
      }
    }

    test('stores only the parents the wallet does not own', () async {
      final phase = await fixture.load('S8-outgoing-spend', 1);
      _scan(fixture, path, cached: true);

      // T5 spends the wallet's own T1, whose parent P is foreign.
      expect(storedTxids(), {phase.ids['P']});
    });

    test('drops a stored parent whose bytes do not hash to its txid', () async {
      final phase = await fixture.load('S10-no-change', 0);
      _scan(fixture, path, cached: true);
      final db = sqlite3.open(ElectrumCacheDatasource.pathFor(path));
      db.execute('UPDATE parent_transaction SET raw = ?', [
        Uint8List.fromList([1, 2, 3]),
      ]);
      db.close();

      _scan(fixture, path, cached: true);

      // The bad row was dropped by the prefill and fetched again.
      expect(storedTxids(), {phase.ids['P']});
      final check = sqlite3.open(ElectrumCacheDatasource.pathFor(path));
      addTearDown(check.close);
      final raw = check.select('SELECT raw FROM parent_transaction').single;
      expect((raw['raw'] as Uint8List).length, greaterThan(3));
    });

    test('an unreadable sidecar is rebuilt', () {
      File(ElectrumCacheDatasource.pathFor(path))
          .writeAsStringSync('not sqlite');

      final cache = ElectrumCacheDatasource.open(path);
      addTearDown(() => cache?.close());

      expect(cache, isNotNull);
      expect(cache?.rebuilt, isTrue);
      expect(storedTxids(), isEmpty);
    });

    test('a readable sidecar is not reported as rebuilt', () {
      final cache = ElectrumCacheDatasource.open(path);
      addTearDown(() => cache?.close());

      expect(cache?.rebuilt, isFalse);
    });

    test('describe reports the cache state with counts only', () {
      const prefill = (
        transactions: 3,
        parents: 2,
        anchors: 1,
        droppedParents: 0,
        failed: false,
      );
      expect(
        ElectrumCacheDatasource.describe(
          opened: true,
          rebuilt: false,
          prefill: prefill,
          parents: (stored: 4, failed: false),
        ),
        'cache=ok prefilled_txs=3 prefilled_parents=2 anchors=1 '
        'dropped_parents=0 stored_parents=4',
      );
      expect(
        ElectrumCacheDatasource.describe(opened: false, rebuilt: false),
        startsWith('cache=unavailable '),
      );
      expect(
        ElectrumCacheDatasource.describe(
          opened: true,
          rebuilt: true,
          prefill: prefill,
        ),
        startsWith('cache=rebuilt '),
      );
      expect(
        ElectrumCacheDatasource.describe(
          opened: true,
          rebuilt: false,
          prefill: (
            transactions: 0,
            parents: 0,
            anchors: 0,
            droppedParents: 0,
            failed: true,
          ),
        ),
        startsWith('cache=degraded '),
      );
    });

    test('delete removes the sidecar', () async {
      await fixture.load('S10-no-change', 0);
      _scan(fixture, path, cached: true);
      expect(File(ElectrumCacheDatasource.pathFor(path)).existsSync(), isTrue);

      ElectrumCacheDatasource.delete(path);

      expect(File(ElectrumCacheDatasource.pathFor(path)).existsSync(), isFalse);
    });
  });
}
