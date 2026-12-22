import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/src/data/swap_integrations.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/domain/swap_store.dart';
import 'package:swaps/src/domain/usecases/log_swap_census_usecase.dart';
import 'package:swaps/src/log.dart';
import 'package:test/test.dart';

class _MockSwapStore extends Mock implements SwapStore {}

class _RecordingReporter implements LoggerReporter {
  final reports = <String>[];

  @override
  void reportError({
    String? message,
    required Object exception,
    required StackTrace stackTrace,
    required ReportCategory category,
  }) {
    reports.add('$message|$exception|$stackTrace|$category');
  }

  @override
  Future<void> reportShout({
    required String message,
    Object? exception,
    StackTrace? stackTrace,
    ReportCategory? category,
  }) async {
    reports.add('$message|$exception|$stackTrace|$category');
  }
}

void main() {
  late Logger previousLogger;
  late SwapsLog previousSwapsLog;
  late Directory tempDir;
  late _RecordingReporter reporter;
  late Logger realLogger;
  late List<(String message, Object? error, StackTrace? stackTrace)> records;
  late _MockSwapStore store;

  setUp(() {
    previousLogger = log;
    previousSwapsLog = swapsLog;
    tempDir = Directory.systemTemp.createTempSync(
      'swaps_census_usecase_privacy_',
    );
    reporter = _RecordingReporter();
    realLogger = Logger.replace(directory: tempDir, reporter: reporter);
    log = realLogger;
    swapsLog = const BullSwapsLog();

    records = <(String, Object?, StackTrace?)>[];
    final sub = realLogger.logger.logger.onRecord.listen(
      (record) =>
          records.add((record.message, record.error, record.stackTrace)),
    );

    addTearDown(() async {
      await sub.cancel();
      await realLogger.flush();
      swapsLog = previousSwapsLog;
      log = previousLogger;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    store = _MockSwapStore();
  });

  test('LogSwapCensusUsecase.execute redacts swap ids, keyIndex, txids, and wallet ids while emitting bounded counts', () async {
    const canarySwapId1 = 'canary-census-swap-id-9001';
    const canarySwapId2 = 'canary-census-swap-id-9002';
    const canarySwapId3 = 'canary-census-swap-id-9003';
    const canarySettledId = 'canary-census-settled-id-9004';
    const canarySendTxid = 'canary-send-txid-9005';
    const canaryRecvTxid = 'canary-recv-txid-9006';
    const canaryRefundTxid = 'canary-refund-txid-9007';
    const canaryWalletId = 'canary-wallet-id-9008';
    const canaryKeyIndex = 77742;

    when(() => store.all()).thenAnswer(
      (_) async => Ok([
        Swap.lnSend(
          id: canarySwapId1,
          keyIndex: canaryKeyIndex,
          type: SwapType.bitcoinToLightning,
          status: SwapStatus.pending,
          network: BitcoinNetwork.mainnet,
          creationTime: DateTime.utc(2026, 7),
          sendWalletId: canaryWalletId,
          invoice: 'lnbc1canaryinvoice',
          paymentAddress: 'bc1qcanaryaddress',
          paymentAmount: 50000,
          sendTxid: canarySendTxid,
          refundTxid: canaryRefundTxid,
        ),
        Swap.lnReceive(
          id: canarySwapId2,
          keyIndex: canaryKeyIndex + 1,
          type: SwapType.lightningToBitcoin,
          status: SwapStatus.completed,
          network: BitcoinNetwork.mainnet,
          creationTime: DateTime.utc(2026, 7),
          receiveWalletId: canaryWalletId,
          invoice: 'lnbc1canaryreceive',
        ),
        Swap.chain(
          id: canarySwapId3,
          keyIndex: canaryKeyIndex + 2,
          type: SwapType.liquidToBitcoin,
          status: SwapStatus.claimable,
          network: LiquidNetwork.mainnet,
          creationTime: DateTime.utc(2026, 7),
          sendWalletId: canaryWalletId,
          receiveWalletId: canaryWalletId,
          paymentAddress: 'lq1canaryaddress',
          paymentAmount: 100000,
          sendTxid: canarySendTxid,
        ),
        Swap.chain(
          id: canarySettledId,
          keyIndex: canaryKeyIndex + 3,
          type: SwapType.liquidToBitcoin,
          status: SwapStatus.completed,
          network: LiquidNetwork.mainnet,
          creationTime: DateTime.utc(2026, 7),
          sendWalletId: canaryWalletId,
          receiveWalletId: canaryWalletId,
          paymentAddress: 'lq1canarysettled',
          paymentAmount: 200000,
          sendTxid: canarySendTxid,
          receiveTxid: canaryRecvTxid,
        ),
      ]),
    );

    final usecase = LogSwapCensusUsecase(store);
    await usecase.execute();

    final persisted = realLogger.logsFile.readAsStringSync();
    final allText = [
      for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
      ...reporter.reports,
      persisted,
    ].join('\n');

    for (final canary in [
      canarySwapId1,
      canarySwapId2,
      canarySwapId3,
      canarySettledId,
      canarySendTxid,
      canaryRecvTxid,
      canaryRefundTxid,
      canaryWalletId,
      '$canaryKeyIndex',
    ]) {
      expect(allText, isNot(contains(canary)));
    }

    const expected =
        'SWAPS: op=swap_census total=4 unresolved=3 '
        'states=bitcoinToLightning.pending=1,'
        'lightningToBitcoin.completed=1,'
        'liquidToBitcoin.claimable=1 '
        'txPresence=send=2,recv=0,refund=1';

    expect(records.map((r) => r.$1).join('\n'), contains(expected));
    expect(persisted, contains(expected));
    expect(reporter.reports, isEmpty);
  });

  test('LogSwapCensusUsecase.execute logs bounded category on store failure without raw reason', () async {
    const canaryReason = 'canary-raw-failure-reason-9009';
    when(() => store.all())
        .thenAnswer((_) async => const Err(SwapsStorageFailure(canaryReason)));

    final usecase = LogSwapCensusUsecase(store);
    await usecase.execute();
    await realLogger.flush();

    final persisted = realLogger.logsFile.readAsStringSync();
    final allText = [
      for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
      ...reporter.reports,
      persisted,
    ].join('\n');

    expect(allText, isNot(contains(canaryReason)));

    const expected = 'SWAPS: op=swap_census failed category=storage';
    expect(records.map((r) => r.$1).join('\n'), contains(expected));
    expect(persisted, contains(expected));
    expect(reporter.reports, isEmpty);
  });
}
