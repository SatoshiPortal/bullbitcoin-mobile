import 'dart:convert';
import 'dart:io';

import 'package:ark/ark.dart';
import 'package:ark/ark_setup.dart';
import 'package:ark/src/data/ark_address_lookup.dart';
import 'package:ark/src/data/ark_codec.dart';
import 'package:ark/src/data/ark_store.dart';
import 'package:ark/src/data/bark_ark_client.dart';
import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

import '../support/fake_native.dart';

void main() {
  late Directory temp;
  late FakeOpener native;
  late FakeChild child;
  late BarkArkClient client;
  late HttpServer esplora;
  late ArkAccountConfig config;
  final lookups = <String>[];
  final posts = <String>[];
  final savedAtPost = <Map<String, Object?>?>[];
  var unspent = <Map<String, Object?>>[];
  var payments = <Map<String, Object?>>[];
  var lookupStatus = 200;
  final account = ArkAccountId(
    parent: Fingerprint('12345678'),
    network: BitcoinNetwork.regtest,
    serverIdentity: 'server',
  );
  final first = '${'a' * 64}:0', second = '${'b' * 64}:1';
  final sweepTxid = 'c' * 64;

  Map<String, Object?> output(String outpoint, {bool confirmed = true}) => {
    'txid': outpoint.split(':').first,
    'vout': int.parse(outpoint.split(':').last),
    'value': 50000,
    'status': {'confirmed': confirmed},
  };
  BarkArkClient build(ArkExecutionMode mode) => BarkArkClient(
    storagePath: temp.path,
    childProvider: child,
    transactionVerifier: FakeVerifier(),
    executionPolicy: FakePolicy(),
    executionMode: mode,
    stageBudget: FakeBudget(),
    opener: native,
    preflight: FakePreflight(),
    clock: () => DateTime.utc(2026, 11, 17),
  );
  T requireOk<T>(Result<T, ArkWalletFailure> result) {
    if (result case Ok(:final value)) return value;
    fail('Expected success');
  }

  ArkStore readStore() => ArkStore.open(
    '${ArkStore.accountPath(temp.path, account)}/state.sqlite',
    create: false,
    readOnly: true,
  );

  setUp(() async {
    lookups.clear();
    posts.clear();
    savedAtPost.clear();
    unspent = [];
    payments = [];
    lookupStatus = 200;
    temp = Directory.systemTemp.createTempSync('ark-expiry-payout-');
    esplora = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    esplora.listen((request) async {
      if (request.method == 'GET') {
        lookups.add(request.uri.path);
        request.response.statusCode = lookupStatus;
        request.response.write(
          jsonEncode(request.uri.path.endsWith('/txs') ? payments : unspent),
        );
      } else {
        expect(request.uri.path, '/api/tx');
        posts.add(await utf8.decoder.bind(request).join());
        final store = readStore();
        savedAtPost.add(store.get('expiry-payout-sweep'));
        store.close();
        request.response.write(sweepTxid);
      }
      await request.response.close();
    });
    config = ArkAccountConfig(
      id: account,
      arkUrl: Uri.parse('http://localhost:3535'),
      primaryEsploraUrl: Uri.parse('http://127.0.0.1:${esplora.port}/api'),
    );
    native = FakeOpener()
      ..expiryPayouts = true
      ..payoutSweep = (outpoints, destination) =>
          (txid: sweepTxid, raw: 'beef', inputs: outpoints);
    child = FakeChild();
    client = build(ArkExecutionMode.foreground);
    requireOk(await client.create(config));
  });
  tearDown(() async {
    await client.close();
    await esplora.close(force: true);
    temp.deleteSync(recursive: true);
  });

  group('sweep', () {
    var destinations = 0;
    Future<String?> destination() async => 'secure-${++destinations}';
    Future<String?> sweep() async => requireOk(
      await client.sweepExpiryPayouts(account, destination: destination),
    );
    setUp(() => destinations = 0);

    test('a wallet with no payout on record asks the chain once, then opens '
        'nothing', () async {
      expect(await sweep(), isNull);
      expect(lookups, ['/api/address/payout-address/utxo']);
      final opens = native.opens, children = child.calls;
      expect(await sweep(), isNull);
      expect(lookups, hasLength(1));
      expect(native.opens, opens);
      expect(child.calls, children);
      expect(destinations, 0);
    });

    test('a payout a sync recorded is sent on, saved before it is '
        'sent', () async {
      expect(await sweep(), isNull);
      native.paidPayout = true;
      requireOk(await client.synchronize(account, renew: false));
      unspent = [output(first), output(second, confirmed: false)];
      final asked = <List<String>>[];
      native.payoutSweep = (outpoints, destination) {
        asked.add([...outpoints, destination]);
        return (txid: sweepTxid, raw: 'beef', inputs: outpoints);
      };

      expect(await sweep(), sweepTxid);
      expect(asked, [
        [first, 'secure-1'],
      ]);
      expect(posts, ['beef']);
      expect(savedAtPost.single, {
        'address': 'secure-1',
        'txid': sweepTxid,
        'inputs': [first],
      });
    });

    test('a sweep that has not reached the chain keeps its address; a later '
        'payout gets a new one', () async {
      unspent = [output(first)];
      expect(await sweep(), sweepTxid);
      expect(await sweep(), sweepTxid);
      expect(posts, hasLength(2));
      expect(destinations, 1);

      unspent = [];
      expect(await sweep(), isNull);
      unspent = [output(second)];
      expect(await sweep(), sweepTxid);
      expect(destinations, 2);
      expect(savedAtPost.last?['address'], 'secure-2');
    });

    test('a payout the fee would take stays and keeps its address', () async {
      unspent = [output(first)];
      native.payoutSweep = (_, _) => null;
      expect(await sweep(), isNull);
      expect(await sweep(), isNull);
      expect(posts, isEmpty);
      expect(destinations, 1);
    });

    test('nothing is signed without a destination', () async {
      unspent = [output(first)];
      var prepared = 0;
      native.payoutSweep = (_, _) {
        prepared++;
        return null;
      };
      expect(
        requireOk(
          await client.sweepExpiryPayouts(
            account,
            destination: () async => null,
          ),
        ),
        isNull,
      );
      expect(prepared, 0);
      expect(posts, isEmpty);
    });

    test('a wallet paid to another key asks nothing of the chain', () async {
      native.payoutAddress = null;
      unspent = [output(first)];
      expect(await sweep(), isNull);
      expect(lookups, isEmpty);
      expect(destinations, 0);
    });

    test('a refused lookup is tried again on the next pass', () async {
      lookupStatus = 503;
      expect(
        await client.sweepExpiryPayouts(account, destination: destination),
        isA<Err<String?, ArkWalletFailure>>(),
      );
      lookupStatus = 200;
      unspent = [output(first)];
      expect(await sweep(), sweepTxid);
    });

    test('the background never sweeps', () async {
      await client.close();
      client = build(ArkExecutionMode.backgroundExisting);
      final opens = native.opens;
      expect(
        await client.sweepExpiryPayouts(account, destination: destination),
        isA<Err<String?, ArkWalletFailure>>(),
      );
      expect(native.opens, opens);
      expect(lookups, isEmpty);
    });
  });

  test('a stored VTXO keeps what the server reported of its payout', () {
    ArkVtxo stored(ArkExpiryPayout? payout) => vtxoFromJson(
      vtxoToJson(
        ArkVtxo(
          id: 'a',
          amount: Sats.fromInt(50000),
          expiryHeight: 50,
          state: ArkVtxoState.spent,
          payout: payout,
        ),
      ),
    );
    for (final payout in [...ArkExpiryPayout.values, null]) {
      expect(stored(payout).payout, payout);
    }
    // A store that kept only whether there was a payout.
    final old = vtxoToJson(stored(null));
    expect(vtxoFromJson({...old, 'payout': true}).expiryPayout, true);
    expect(vtxoFromJson({...old, 'payout': false}).expiryPayout, false);
    expect(stored(null).payoutAt, isNull);
    final at = DateTime.utc(2026, 11, 16, 23);
    expect(
      vtxoFromJson(
        vtxoToJson(stored(null).withPayout(null, at: at, txid: null)),
      ).payoutAt,
      at,
    );
    expect(
      vtxoFromJson(
        vtxoToJson(stored(null).withPayout(null, at: at, txid: sweepTxid)),
      ).payoutTxid,
      sweepTxid,
    );
  });

  test('a payout keeps the time worked out when it was first seen', () async {
    ArkVtxo expired(ArkExpiryPayout payout) => ArkVtxo(
      id: FakeOpener.firstId,
      amount: Sats.fromInt(50000),
      expiryHeight: 94,
      state: ArkVtxoState.spent,
      payout: payout,
    );
    Future<DateTime?> listedAt() async =>
        requireOk(await client.synchronize(account, renew: false))
            .snapshot
            .shownMovements
            .singleWhere((m) => m.kind == ArkMovementKind.expiryPayout)
            .createdAt;
    // Six blocks after the expiry, at ten minutes a block.
    final first = DateTime.utc(2026, 11, 16, 23);
    native.tip = 100;
    native.inventoryOverride = [expired(ArkExpiryPayout.pending)];
    expect(await listedAt(), first);

    native.tip = 130;
    native.inventoryOverride = [expired(ArkExpiryPayout.paid)];
    expect(await listedAt(), first);
    await client.close();
    client = build(ArkExecutionMode.foreground);
    expect(await listedAt(), first);
  });

  group('on-chain', () {
    final root = '${'d' * 64}:1', payoutTxid = 'e' * 64;
    final block = DateTime.utc(2026, 11, 16, 23, 48);
    void vtxo(ArkExpiryPayout payout) => native.inventoryOverride = [
      ArkVtxo(
        id: FakeOpener.firstId,
        amount: Sats.fromInt(50000),
        expiryHeight: 94,
        state: ArkVtxoState.spent,
        anchor: root,
        payout: payout,
      ),
    ];
    Map<String, Object?> payment({
      String? spends,
      String to = 'payout-address',
      bool confirmed = true,
    }) => {
      'txid': payoutTxid,
      'vin': [
        {
          'txid': (spends ?? root).split(':').first,
          'vout': int.parse((spends ?? root).split(':').last),
        },
      ],
      'vout': [
        {'scriptpubkey_address': to, 'value': 49980},
      ],
      'status': {
        'confirmed': confirmed,
        if (confirmed) 'block_time': block.millisecondsSinceEpoch ~/ 1000,
      },
    };
    Future<ArkMovement> listed() async =>
        requireOk(await client.synchronize(account, renew: false))
            .snapshot
            .shownMovements
            .singleWhere((m) => m.kind == ArkMovementKind.expiryPayout);
    Iterable<String> asked() => lookups.where((path) => path.endsWith('/txs'));

    setUp(() => native.tip = 100);

    test('one confirmation completes a payout the server still calls '
        'pending', () async {
      vtxo(ArkExpiryPayout.pending);
      payments = [payment(confirmed: false)];
      final sent = await listed();
      expect(sent.status, ArkMovementStatus.pending);
      expect(sent.transactionId, payoutTxid);
      expect(sent.expiryHeight, 94);
      expect(sent.completedAt, isNull);

      payments = [payment()];
      final paid = await listed();
      expect(paid.status, ArkMovementStatus.successful);
      expect(paid.transactionId, payoutTxid);
      expect(paid.completedAt, block);
      final store = readStore();
      expect(store.get('expiry-payout-paid'), isNotNull);
      store.close();

      // Kept, and not asked again, while the server still says pending.
      payments = [];
      expect((await listed()).status, ArkMovementStatus.successful);
    });

    test('only the transaction that spends the output of the VTXO and pays '
        'this wallet is its payout', () async {
      vtxo(ArkExpiryPayout.pending);
      for (final other in [
        payment(spends: '${'f' * 64}:1'),
        payment(to: 'someone-else'),
      ]) {
        payments = [other];
        final shown = await listed();
        expect(shown.status, ArkMovementStatus.pending);
        expect(shown.transactionId, isNull);
      }
    });

    test('a refused lookup leaves the payout as the server reports '
        'it', () async {
      vtxo(ArkExpiryPayout.pending);
      lookupStatus = 503;
      expect((await listed()).status, ArkMovementStatus.pending);
    });

    test('a paid payout that is not found is looked for once', () async {
      vtxo(ArkExpiryPayout.paid);
      expect((await listed()).transactionId, isNull);
      await listed();
      expect(asked(), hasLength(1));
    });

    test('a forfeited payout asks nothing of the chain', () async {
      vtxo(ArkExpiryPayout.forfeited);
      await listed();
      expect(asked(), isEmpty);
    });
  });

  test('a payout accounts for its VTXO', () async {
    ArkVtxo expired(ArkVtxoState state, {bool payout = false}) => ArkVtxo(
      id: FakeOpener.firstId,
      amount: Sats.fromInt(50000),
      expiryHeight: 50,
      state: state,
      payout: payout ? ArkExpiryPayout.paid : null,
    );
    Future<ArkSnapshot> synchronize() async =>
        requireOk(await client.synchronize(account, renew: false)).snapshot;
    final other = ArkVtxo(
      id: FakeOpener.secondId,
      amount: Sats.fromInt(10000),
      expiryHeight: 1100,
      state: ArkVtxoState.spendable,
    );
    native.inventoryOverride = [expired(ArkVtxoState.spendable), other];
    await synchronize();

    native.inventoryOverride = [expired(ArkVtxoState.spent), other];
    ArkVtxoState state(ArkSnapshot snapshot) =>
        snapshot.vtxos.singleWhere((v) => v.id == FakeOpener.firstId).state;
    expect(state(await synchronize()), ArkVtxoState.unknown);

    native.inventoryOverride = [
      expired(ArkVtxoState.spent, payout: true),
      other,
    ];
    final settled = await synchronize();
    expect(state(settled), ArkVtxoState.spent);
    expect(settled.stale, isFalse);
    final store = readStore();
    expect(
      store.get('inventory-retirements')?[FakeOpener.firstId],
      containsPair('payout', true),
    );
    store.close();
  });

  test('the address lookup keeps confirmed outputs only and bounds its '
      'reply', () async {
    final source = config.primaryEsploraUrl;
    unspent = [
      output(first),
      output(second, confirmed: false),
      {
        'txid': 'not-a-txid',
        'vout': 0,
        'status': {'confirmed': true},
      },
    ];
    const lookup = HttpArkAddressLookup();
    expect(await lookup.confirmedUnspent(source, 'payout-address'), [first]);

    unspent = [for (var i = 0; i < 30; i++) output('${'d' * 64}:$i')];
    expect(
      await lookup.confirmedUnspent(source, 'payout-address'),
      hasLength(20),
    );

    unspent = [for (var i = 0; i < 1000; i++) output('${'e' * 64}:$i')];
    await expectLater(
      lookup.confirmedUnspent(source, 'payout-address'),
      throwsA(isA<FormatException>()),
    );
  });
}
