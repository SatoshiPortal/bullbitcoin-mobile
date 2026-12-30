import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:boltz_stream/boltz_stream.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, Network, NetworkEnv, NetworkPersistenceCode;
import 'package:rust_bindings/boltz.dart' as boltz;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/data/models/swap_model.dart';
import 'package:swaps/src/data/models/swap_network.dart';
import 'package:swaps/src/data/swap_integrations.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/log.dart';
import 'package:swaps/src/util.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _FakeBoltzWebSocket extends Fake implements BoltzWebSocket {
  final controller = StreamController<boltz.SwapStreamStatus>.broadcast();
  final subscribed = <List<String>>[];

  @override
  Stream<boltz.SwapStreamStatus> get stream => controller.stream;

  @override
  void subscribe(List<String> swapIds) => subscribed.add(swapIds);

  @override
  void unsubscribe(List<String> swapIds) {}

  @override
  void dispose() {
    controller.close();
  }
}

class _MockSwapStorage extends Mock implements SwapStorage {}

class _OpaqueTransportFailure implements Exception {
  bool formatted = false;

  @override
  String toString() {
    formatted = true;
    throw StateError('canary-transport-formatting');
  }
}

class _CapturedReport {
  final String? message;
  final Object exception;
  final StackTrace stackTrace;
  final ReportCategory category;

  const _CapturedReport({
    required this.message,
    required this.exception,
    required this.stackTrace,
    required this.category,
  });
}

class _RecordingReporter implements LoggerReporter {
  final errorReports = <_CapturedReport>[];

  @override
  void reportError({
    String? message,
    required Object exception,
    required StackTrace stackTrace,
    required ReportCategory category,
  }) {
    errorReports.add(
      _CapturedReport(
        message: message,
        exception: exception,
        stackTrace: stackTrace,
        category: category,
      ),
    );
  }

  @override
  Future<void> reportShout({
    required String message,
    Object? exception,
    StackTrace? stackTrace,
    ReportCategory? category,
  }) async {}
}

void main() {
  SwapNetworkTestBinding();

  setUpAll(() async {
    await BullSdk.init();
    registerFallbackValue(<Network>{});
    registerFallbackValue(
      SwapModel.lnReceive(
        id: 'fallback',
        type: SwapType.lightningToBitcoin.name,
        status: SwapStatus.pending.name,
        network: swapNetworkForType(
          SwapType.lightningToBitcoin,
          NetworkEnv.regtest,
        ).persistenceCode,
        keyIndex: 0,
        creationTime: 0,
        receiveWalletId: 'w',
        invoice: 'lnbcrt1',
      ),
    );
    Future<void> voidWrite() async {}
    registerFallbackValue(voidWrite);
  });

  test('real BoltzDatasource.checkLockupOutspends returns outspend data while logging only fixed kind and empty flag', () async {
    final previousLogger = log;
    final previousSwapsLog = swapsLog;
    final tempDir = Directory.systemTemp.createTempSync(
      'swaps_datasource_outspend_',
    );
    final reporter = _RecordingReporter();
    final realLogger = Logger.replace(directory: tempDir, reporter: reporter);
    log = realLogger;
    swapsLog = const BullSwapsLog();

    final records = <String>[];
    final sub = realLogger.logger.logger.onRecord.listen(
      (record) => records.add(record.message),
    );

    const canarySwapId = 'canary-outspend-swap-id-3333';
    const canaryLockupTxid =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const canarySpenderTxid =
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    const canaryValueSat = 987654;
    const canaryTimestamp = 1750099887;

    var returnEmptyOutspends = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      request.response.headers.contentType = ContentType.json;
      if (path.endsWith('/swap/reverse/$canarySwapId/transaction')) {
        request.response.write(
          jsonEncode({
            'id': canaryLockupTxid,
            'hex': '00',
            'timeoutBlockHeight': 100,
          }),
        );
      } else if (path == '/tx/$canaryLockupTxid/outspends') {
        if (returnEmptyOutspends) {
          request.response.statusCode = HttpStatus.notFound;
        } else {
          request.response.write(
            jsonEncode([
              {
                'spent': true,
                'txid': canarySpenderTxid,
                'status': {'block_time': canaryTimestamp},
              },
            ]),
          );
        }
      } else if (path == '/tx/$canaryLockupTxid') {
        request.response.write(
          jsonEncode({
            'vout': [
              {'value': canaryValueSat},
            ],
          }),
        );
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final baseUrl = 'http://127.0.0.1:${server.port}';
    final datasource = BoltzDatasource(
      url: baseUrl,
      webSocketUrl: 'ws://127.0.0.1:${server.port}/ws',
      bitcoinExplorerUrl: baseUrl,
      environment: NetworkEnv.regtest,
      boltzStore: _MockSwapStorage(),
    );

    addTearDown(() async {
      datasource.dispose();
      await server.close(force: true);
      await sub.cancel();
      await realLogger.flush();
      swapsLog = previousSwapsLog;
      log = previousLogger;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    final nonEmpty = await datasource.checkLockupOutspends(
      swapId: canarySwapId,
      swapType: SwapType.lightningToBitcoin,
      network: BitcoinNetwork.regtest,
      isClaim: true,
    );
    expect(nonEmpty, hasLength(1));
    expect(nonEmpty.single.txid, canarySpenderTxid);
    expect(
      nonEmpty.single.timestamp,
      DateTime.fromMillisecondsSinceEpoch(canaryTimestamp * 1000),
    );

    returnEmptyOutspends = true;
    final empty = await datasource.checkLockupOutspends(
      swapId: canarySwapId,
      swapType: SwapType.lightningToBitcoin,
      network: BitcoinNetwork.regtest,
      isClaim: true,
    );
    expect(empty, isEmpty);

    await swapsLog.flush();
    final persisted = realLogger.logsFile.readAsStringSync();
    final allText = [...records, persisted].join('\n');

    expect(allText, isNot(contains(canarySwapId)));
    expect(allText, isNot(contains(canaryLockupTxid)));
    expect(allText, isNot(contains(canarySpenderTxid)));
    expect(allText, isNot(contains('$canaryValueSat')));
    expect(allText, isNot(contains('$canaryTimestamp')));
    expect(allText, isNot(contains('vout=')));
    expect(allText, isNot(contains('network=')));
    expect(reporter.errorReports, isEmpty);
    for (final output in [records.join('\n'), persisted]) {
      expect(
        output,
        contains('[Boltz] outspend report kind=claim empty=false'),
      );
      expect(output, contains('[Boltz] outspend report kind=claim empty=true'));
    }
  });

  test('BoltzDatasource websocket, reconcile, and event failure logs redact swap ids and foreign errors', () async {
    final previousLogger = log;
    final previousSwapsLog = swapsLog;
    final tempDir = Directory.systemTemp.createTempSync('swaps_datasource_ws_');
    final reporter = _RecordingReporter();
    final realLogger = Logger.replace(directory: tempDir, reporter: reporter);
    log = realLogger;
    swapsLog = const BullSwapsLog();

    final refused = Completer<void>();
    final failed = Completer<void>();
    final records = <(String message, Object? error, StackTrace? stackTrace)>[];
    final sub = realLogger.logger.logger.onRecord.listen((record) {
      records.add((record.message, record.error, record.stackTrace));
      if (record.message.contains('event refused') && !refused.isCompleted) {
        refused.complete();
      }
      if (record.message.contains('failed to process event') &&
          !failed.isCompleted) {
        failed.complete();
      }
    });

    const canarySwapId = 'canary-ws-swap-id-5555';
    const canaryWsError = 'canary-ws-transport-error';
    const canaryFrameError = 'canary-ws-frame-error';
    const canaryProcessError = 'canary-process-event-error';
    const canaryReconcileBody = 'canary-reconcile-http-body';
    const canaryForeignTrace = 'canary-foreign-event-trace';

    final processException = StateError(canaryProcessError);
    final opaqueTransportFailure = _OpaqueTransportFailure();
    late void Function(Object error) capturedOnError;
    final fakeWs = _FakeBoltzWebSocket();
    final storage = _MockSwapStorage();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write(canaryReconcileBody);
      await request.response.close();
    });

    final datasource = BoltzDatasource(
      url: 'http://127.0.0.1:${server.port}',
      webSocketUrl: 'ws://127.0.0.1:${server.port}/ws',
      environment: NetworkEnv.regtest,
      boltzStore: storage,
      webSocketFactory:
          (url, {headers, onDone, onError, onConnected, onConnectFailed}) {
            if (onError == null) {
              throw StateError('Expected BoltzDatasource to provide onError');
            }
            capturedOnError = onError;
            return fakeWs;
          },
    );

    addTearDown(() async {
      datasource.dispose();
      await server.close(force: true);
      await sub.cancel();
      await realLogger.flush();
      swapsLog = previousSwapsLog;
      log = previousLogger;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    // 1. Subscribe + websocket error + error frame.
    datasource.subscribeToSwaps([canarySwapId]);
    capturedOnError(StateError(canaryWsError));
    capturedOnError(opaqueTransportFailure);
    fakeWs.controller.add(
      const boltz.SwapStreamStatus(
        id: '',
        status: boltz.SwapStatus.swapError,
        error: canaryFrameError,
      ),
    );

    // 2. Event causing ambiguous identity warning.
    when(() => storage.fetchUnique(any(), canarySwapId))
        .thenThrow(const SwapAmbiguousIdentityException());
    fakeWs.controller.add(
      const boltz.SwapStreamStatus(
        id: canarySwapId,
        status: boltz.SwapStatus.txnMempool,
      ),
    );
    await refused.future;
    expect(reporter.errorReports, isEmpty);

    // 3. Event causing severe processing error.
    when(() => storage.fetchUnique(any(), canarySwapId)).thenAnswer(
      (_) async => Error.throwWithStackTrace(
        processException,
        StackTrace.fromString(canaryForeignTrace),
      ),
    );
    fakeWs.controller.add(
      const boltz.SwapStreamStatus(
        id: canarySwapId,
        status: boltz.SwapStatus.txnConfirmed,
      ),
    );
    await failed.future;

    // 4. Reconcile HTTP failure.
    await datasource.reconcileSwaps([canarySwapId]);
    await swapsLog.flush();

    expect(reporter.errorReports, hasLength(1));
    for (final report in reporter.errorReports) {
      expect(report.message, 'SWAPS: engine failure');
      expect(report.exception, isNot(same(processException)));
      expect(report.exception, 'swaps');
      expect('${report.stackTrace}', contains('BullSwapsLog.severe'));
    }

    final persisted = realLogger.logsFile.readAsStringSync();
    final allText = [
      for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
      for (final report in reporter.errorReports)
        '${report.message}\n${report.exception}\n${report.stackTrace}',
      persisted,
    ].join('\n');
    expect(allText, isNot(contains(canarySwapId)));
    expect(allText, isNot(contains(canaryWsError)));
    expect(allText, isNot(contains(canaryFrameError)));
    expect(allText, isNot(contains(canaryProcessError)));
    expect(allText, isNot(contains(canaryReconcileBody)));
    expect(allText, isNot(contains(canaryForeignTrace)));
    expect(allText, isNot(contains('canary-transport-formatting')));
    expect(opaqueTransportFailure.formatted, isFalse);

    final recordMessages = records.map((r) => r.$1).join('\n');
    expect(
      recordMessages,
      contains('[Boltz] websocket error op=websocket_transport category=state'),
    );
    expect(
      persisted,
      contains(
        '[Boltz] websocket error op=websocket_transport category=unknown',
      ),
    );
    expect(
      recordMessages,
      contains('[Boltz] websocket error frame op=websocket_frame'),
    );
    expect(
      recordMessages,
      contains('[Boltz] event status=txnMempool op=websocket_event'),
    );
    expect(
      recordMessages,
      contains(
        '[Boltz] swap id stored on both chains, event refused op=process_event category=storage',
      ),
    );
    expect(
      recordMessages,
      contains(
        '[Boltz] failed to process event op=process_event category=state',
      ),
    );
    expect(
      recordMessages,
      contains('[Boltz] reconcile failed op=reconcile category=network'),
    );
  });
}
