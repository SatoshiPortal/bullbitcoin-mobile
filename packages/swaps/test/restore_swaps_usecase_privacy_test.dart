import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/src/data/swap_integrations.dart';
import 'package:swaps/src/domain/entities/restored_swap.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/swap_resolver.dart';
import 'package:swaps/src/domain/swap_store.dart';
import 'package:swaps/src/domain/usecases/restore_swaps_usecase.dart';
import 'package:swaps/src/log.dart';
import 'package:test/test.dart';

class _MockSwapResolver extends Mock implements SwapResolver {}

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
  test('RestoreSwapsUsecase.execute redacts swap id from LogRecord, reporter, and persisted log file while preserving restored result', () async {
    final previousLogger = log;
    final previousSwapsLog = swapsLog;
    final tempDir = Directory.systemTemp.createTempSync(
      'swaps_restore_usecase_privacy_',
    );
    final reporter = _RecordingReporter();
    final realLogger = Logger.replace(directory: tempDir, reporter: reporter);
    log = realLogger;
    swapsLog = const BullSwapsLog();

    final records = <(String message, Object? error, StackTrace? stackTrace)>[];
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

    const canarySwapId = 'canary-restore-usecase-swap-id-9001';
    final resolver = _MockSwapResolver();
    final store = _MockSwapStore();

    when(() => resolver.restore()).thenAnswer(
      (_) async => Ok([
        RestoredSwap(
          environment: NetworkEnv.mainnet,
          id: canarySwapId,
          kind: RestoredSwapKind.lightningReceive,
          status: SwapStatus.claimable,
          recoverable: true,
          amountSat: 50000,
          createdAt: DateTime.utc(2026, 7),
          fromAsset: 'BTC',
          toAsset: 'BTC',
        ),
      ]),
    );
    when(() => store.all()).thenAnswer((_) async => const Ok([]));

    final usecase = RestoreSwapsUsecase(resolver, store);
    final result = await usecase.execute();

    final list = switch (result) {
      Ok(:final value) => value,
      Err(:final failure) => fail('Expected Ok, got Err($failure)'),
    };
    expect(list, hasLength(1));
    expect(list.single.swap.id, canarySwapId);
    expect(list.single.existsLocally, isFalse);
    expect(list.single.isRescuable, isTrue);

    final persisted = realLogger.logsFile.readAsStringSync();
    final allText = [
      for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
      ...reporter.reports,
      persisted,
    ].join('\n');
    expect(allText, isNot(contains(canarySwapId)));

    final recordMessages = records.map((r) => r.$1).join('\n');
    expect(
      recordMessages,
      contains(
        'SWAPS: restore kind=lightningReceive recoverable=true local=false => rescuable=true',
      ),
    );

    expect(
      persisted,
      contains(
        'SWAPS: restore kind=lightningReceive recoverable=true local=false => rescuable=true',
      ),
    );
    expect(reporter.reports, isEmpty);
  });
}
