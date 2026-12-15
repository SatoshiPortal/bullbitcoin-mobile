import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:mocktail/mocktail.dart' show Fake;
import 'package:primitives/primitives.dart'
    show
        BitcoinNetwork,
        LiquidNetwork,
        Network,
        NetworkEnv,
        NetworkPersistenceCode;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _Headers extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void forEach(void Function(String name, List<String> values) action) {
    action(HttpHeaders.contentTypeHeader, ['application/json']);
  }
}

class _Response extends Fake implements HttpClientResponse {
  final String body;
  _Response(this.body);

  Stream<Uint8List> get _bytes =>
      Stream.value(Uint8List.fromList(utf8.encode(body)));

  @override
  int get statusCode => HttpStatus.ok;
  @override
  String get reasonPhrase => 'OK';
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  HttpHeaders get headers => _Headers();
  @override
  Stream<R> cast<R>() => _bytes.cast<R>();
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _bytes.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

class _Request extends Fake implements HttpClientRequest {
  final _Transport transport;
  final String path;
  _Request(this.transport, this.path);

  @override
  final HttpHeaders headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  bool persistentConnection = true;

  @override
  Future<HttpClientResponse> close() async =>
      _Response(jsonEncode({'status': 'transaction.mempool'}));

  @override
  void abort([Object? exception, StackTrace? stackTrace]) {}
}

/// Only the IO transport is faked. Dio, cancellation, native status parsing,
/// the per-swap mutation queue, the status mapper, SwapStorage and Drift stay
/// real.
class _Client extends Fake implements HttpClient {
  final _Transport transport;
  _Client(this.transport);

  @override
  Duration? connectionTimeout;
  @override
  Duration idleTimeout = const Duration(seconds: 3);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) async {
    transport.requested.add(uri.path);
    return _Request(transport, uri.path);
  }

  @override
  void close({bool force = false}) {}
}

class _Transport {
  final requested = <String>[];
  late final HttpClient client = _Client(this);

  Future<T> run<T>(Future<T> Function() body) =>
      HttpOverrides.runZoned(body, createHttpClient: (_) => client);
}

class _InterleavedStorage extends SwapStorage {
  Future<void> Function()? beforeStore;

  _InterleavedStorage(DriftSwapRowStore rows)
    : super(rows: rows, secrets: ReproKeychainBackend().capability);

  @override
  Future<void> store(SwapModel swap) async {
    await beforeStore?.call();
    await super.store(swap);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => BullSdk.init());

  const id = 'eventshared1';
  const bitcoin = BitcoinNetwork.mainnet;
  const liquid = LiquidNetwork.mainnet;

  late BoltzSwapsDatabase db;
  late SwapStorage storage;

  setUp(() {
    db = BoltzSwapsDatabase(NativeDatabase.memory());
    storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: ReproKeychainBackend().capability,
    );
  });

  tearDown(() => db.close());

  SwapModel row(Network network) => SwapModel.lnReceive(
    id: id,
    type: network == liquid
        ? SwapType.lightningToLiquid.name
        : SwapType.lightningToBitcoin.name,
    status: SwapStatus.pending.name,
    network: network.persistenceCode,
    keyIndex: 0,
    creationTime: 0,
    receiveWalletId: 'public-wallet',
    invoice: 'public-invoice',
  );

  BoltzDatasource datasource() => BoltzDatasource(
    url: 'http://unused.invalid',
    environment: NetworkEnv.mainnet,
    boltzStore: storage,
    webSocketFactory: (url, {headers, onDone, onError}) =>
        throw StateError('Websocket must stay off'),
  );

  test(
    'an event for an id stored on both chains leaves both rows alone',
    () async {
      await storage.store(row(bitcoin));
      await storage.store(row(liquid));
      final transport = _Transport();

      await transport.run(() async {
        final boltz = datasource();
        try {
          await boltz.reconcileSwaps([id]);
        } finally {
          boltz.dispose();
        }
      });

      expect(
        transport.requested,
        contains('/swap/$id'),
        reason: 'the event itself must have been admitted for processing',
      );
      expect(
        (await storage.fetch(bitcoin, id))?.status,
        SwapStatus.pending.name,
        reason:
            'an ambiguous id is refused, not advanced on an arbitrary chain',
      );
      expect(
        (await storage.fetch(liquid, id))?.status,
        SwapStatus.pending.name,
      );

      // The refusal must also release the write locks: a later by-id write of
      // the same id still completes.
      var wrote = false;
      await storage
          .mutateAny({bitcoin, liquid}, id, () async => wrote = true)
          .timeout(const Duration(seconds: 5));
      expect(wrote, isTrue);
    },
  );

  test('a single row still receives its event on its own chain', () async {
    await storage.store(row(liquid));
    final transport = _Transport();

    await transport.run(() async {
      final boltz = datasource();
      try {
        await boltz.reconcileSwaps([id]);
      } finally {
        boltz.dispose();
      }
    });

    expect((await storage.fetch(liquid, id))?.status, 'claimable');
    expect(
      await storage.fetch(bitcoin, id),
      isNull,
      reason: 'the event belongs to the stored row and creates nothing else',
    );
  });

  test('a refused status regression is not emitted to the watcher', () async {
    final rows = DriftSwapRowStore(db);
    final interleaved = _InterleavedStorage(rows);
    final pending = row(liquid) as LnReceiveSwapModel;
    await rows.store(pending);
    final completed = pending.copyWith(
      status: SwapStatus.completed.name,
      receiveTxid: 'already-claimed',
    );
    interleaved.beforeStore = () => rows.store(completed);
    storage = interleaved;

    await _Transport().run(() async {
      final boltz = datasource();
      final emitted = <SwapModel>[];
      final subscription = boltz.swapUpdatesStream.listen(emitted.add);
      try {
        await boltz.reconcileSwaps([id]);
        await Future<void>.delayed(Duration.zero);
        expect(emitted, [completed]);
        expect(await rows.fetch(liquid, id), completed);
      } finally {
        await subscription.cancel();
        await boltz.close();
      }
    });
  });
}
