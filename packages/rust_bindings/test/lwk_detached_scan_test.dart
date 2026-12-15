import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rust_bindings/lwk.dart' as lwk;
import 'package:rust_bindings/rust_bindings.dart';

void main() {
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);

  test('opening an absent legacy cache does not create it', () async {
    final root = await _walletDirectory();
    final descriptor = await _descriptor();
    final existing = await lwk.Wallet.openExisting(
      network: lwk.LiquidNetwork.regtest,
      dbpath: root.path,
      descriptor: descriptor,
    );
    if (existing != null) addTearDown(existing.dispose);
    expect(existing, isNull);
    expect(await root.list().toList(), isEmpty);
  });

  test(
    'detached scan persists, rejects a stale base, then yields no update',
    () async {
      final root = await _walletDirectory();
      final descriptor = await _descriptor();
      final electrum = await _emptyElectrum();
      const stopAtIndex = 43;
      // Pinned LWK probes full 20-script batches numbered from 0. With empty
      // histories and last_unused=0 it stops after the first batch b with
      // stopAtIndex <= 1 + 20*b. Thus b=3 is the last batch on each chain.
      const scriptsPerChain = 80;
      final original = await lwk.Wallet.init(
        network: lwk.LiquidNetwork.regtest,
        dbpath: root.path,
        descriptor: descriptor,
      );
      final lwk.LiquidScanState state;
      final List<String> receiveHashes;
      final List<String> changeHashes;
      try {
        receiveHashes = await _scriptHashes(original, scriptsPerChain);
        changeHashes = await _changeHashes(root, descriptor, scriptsPerChain);
        state = await original.prepareScan();
      } finally {
        original.dispose();
      }
      addTearDown(state.dispose);

      // No open wallet is needed during the real native Electrum scan.
      final update = await state.fetchUpdate(
        electrumUrl: electrum.url,
        stopAtIndex: stopAtIndex,
        timeout: 2,
      );
      expect(
        electrum.historyRequests,
        contains(receiveHashes[stopAtIndex]),
        reason: 'Receive script at the requested index',
      );
      expect(
        electrum.historyRequests,
        contains(changeHashes[stopAtIndex]),
        reason: 'Change script at the requested index',
      );
      expect(
        electrum.historyRequests,
        unorderedEquals([...receiveHashes, ...changeHashes]),
        reason: 'Exactly the scripts in the four pinned batches on both chains',
      );
      expect(update, isNotEmpty);
      final wallet = await _reopen(root, descriptor);
      try {
        expect(
          await wallet.applyScan(state: state, encryptedUpdate: update),
          lwk.LiquidScanApply.applied,
        );
      } finally {
        wallet.dispose();
      }

      // The conflict must survive reopening from disk, and must be detected
      // even when the network scan reports no update.
      final reopened = await _reopen(root, descriptor);
      final lwk.LiquidScanState fresh;
      try {
        expect(
          await reopened.applyScan(state: state, encryptedUpdate: update),
          lwk.LiquidScanApply.stale,
        );
        expect(
          await reopened.applyScan(state: state),
          lwk.LiquidScanApply.stale,
        );
        fresh = await reopened.prepareScan();
      } finally {
        reopened.dispose();
      }
      addTearDown(fresh.dispose);
      final noUpdate = await fresh.fetchUpdate(
        electrumUrl: electrum.url,
        stopAtIndex: stopAtIndex,
        timeout: 2,
      );
      expect(noUpdate, isNull);
      final current = await _reopen(root, descriptor);
      try {
        // A matching preparation state does not bypass the status check
        // embedded in the serialized update by the SDK.
        expect(
          await current.applyScan(state: fresh, encryptedUpdate: update),
          lwk.LiquidScanApply.stale,
        );
        // Issuing an address above the scan range must be checked separately
        // by the app: LWK's status does not include this derivation.
        await current.address(index: 80);
        expect(
          await current.applyScan(state: fresh, encryptedUpdate: noUpdate),
          lwk.LiquidScanApply.unchanged,
        );
      } finally {
        current.dispose();
      }
    },
  );
}

Future<Directory> _walletDirectory() async {
  final root = await Directory.systemTemp.createTemp('lwk-detached-scan-');
  addTearDown(() => root.delete(recursive: true));
  return root;
}

Future<lwk.Descriptor> _descriptor() => lwk.Descriptor.newConfidentialFromSeed(
  network: lwk.LiquidNetwork.regtest,
  seed: List<int>.filled(64, 0),
);

Future<List<String>> _changeHashes(
  Directory root,
  lwk.Descriptor descriptor,
  int count,
) async {
  // LWK's binding doesn't expose change(). For this synthetic singlesig
  // descriptor, select the second arm of the multipath and let address()
  // derive that single /1/* branch. Omit the original descriptor checksum.
  final body = descriptor.ctDescriptor.split('#').first;
  const multipath = '/<0;1>/*';
  expect(multipath.allMatches(body), hasLength(1));
  final changeWallet = await lwk.Wallet.init(
    network: lwk.LiquidNetwork.regtest,
    dbpath: root.path,
    descriptor: lwk.Descriptor(
      ctDescriptor: body.replaceFirst(multipath, '/1/*'),
    ),
  );
  try {
    return await _scriptHashes(changeWallet, count);
  } finally {
    changeWallet.dispose();
  }
}

Future<List<String>> _scriptHashes(lwk.Wallet wallet, int count) async => [
  for (var index = 0; index < count; index++)
    _electrumScriptHash((await wallet.address(index: index)).standard),
];

String _electrumScriptHash(String address) {
  // The fixture only derives unconfidential Elements regtest P2WPKH:
  // ert1q (version 0), 32 Bech32 words (20 bytes), 6 checksum words.
  expect(address, matches(r'^ert1q[qpzry9x8gf2tvdw0s3jn54khce6mua7l]{38}$'));
  const alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
  var program = BigInt.zero;
  for (final word in address.substring(5, 37).split('')) {
    program = (program << 5) | BigInt.from(alphabet.indexOf(word));
  }
  final byteMask = BigInt.from(0xff);
  final script = [
    0x00, 0x14, // OP_0, push 20 bytes.
    for (var shift = 152; shift >= 0; shift -= 8)
      ((program >> shift) & byteMask).toInt(),
  ];
  return sha256
      .convert(script)
      .bytes
      .reversed
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
}

Future<lwk.Wallet> _reopen(Directory root, lwk.Descriptor descriptor) async {
  final wallet = await lwk.Wallet.openExisting(
    network: lwk.LiquidNetwork.regtest,
    dbpath: root.path,
    descriptor: descriptor,
  );
  if (wallet == null) throw StateError('Missing persisted test wallet');
  return wallet;
}

Future<({String url, List<String> historyRequests})> _emptyElectrum() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final sockets = <Socket>[];
  final historyRequests = <String>[];
  final subscription = server.listen((socket) {
    sockets.add(socket);
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          final request = jsonDecode(line);
          final response = request is List
              ? [
                  for (final item in request)
                    _response(item as Map<String, dynamic>, historyRequests),
                ]
              : _response(request as Map<String, dynamic>, historyRequests);
          socket.writeln(jsonEncode(response));
        });
  });
  addTearDown(() async {
    for (final socket in sockets) {
      socket.destroy();
    }
    await subscription.cancel();
    await server.close();
  });
  return (
    url: 'tcp://${server.address.address}:${server.port}',
    historyRequests: historyRequests,
  );
}

Map<String, Object?> _response(
  Map<String, dynamic> request,
  List<String> historyRequests,
) => {
  'jsonrpc': '2.0',
  'id': request['id'],
  'result': switch (request['method']) {
    'server.version' => ['fixture', '1.4'],
    'server.ping' => null,
    // Elements static-proof header: version, prev hash, merkle root,
    // timestamp, height, and two empty scripts (challenge and solution).
    'blockchain.headers.subscribe' => {
      'height': 1,
      'hex': '01000000${'00' * 64}01000000010000000000',
    },
    'blockchain.scripthash.get_history' => _emptyHistory(
      request,
      historyRequests,
    ),
    final method => throw StateError('Unexpected Electrum method: $method'),
  },
};

List<Object> _emptyHistory(
  Map<String, dynamic> request,
  List<String> historyRequests,
) {
  historyRequests.add((request['params'] as List<Object?>).single as String);
  return [];
}
