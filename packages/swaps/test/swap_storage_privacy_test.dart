import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, LiquidNetwork, Network, NetworkPersistenceCode;
import 'package:swaps/src/data/swap_integrations.dart';
import 'package:swaps/swaps.dart';
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _MockSwapRowStore extends Mock implements SwapRowStore {}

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
  TestWidgetsFlutterBinding.ensureInitialized();

  late Logger previousLogger;
  late SwapsLog previousSwapsLog;
  late Directory tempDir;
  late _RecordingReporter reporter;
  late Logger realLogger;
  late List<(String message, Object? error, StackTrace? stackTrace)> records;
  late BoltzSwapsDatabase db;

  setUp(() {
    previousLogger = log;
    previousSwapsLog = swapsLog;
    tempDir = Directory.systemTemp.createTempSync('swaps_storage_privacy_');
    reporter = _RecordingReporter();
    realLogger = Logger.replace(directory: tempDir, reporter: reporter);
    log = realLogger;
    swapsLog = const BullSwapsLog();

    records = <(String, Object?, StackTrace?)>[];
    final sub = realLogger.logger.logger.onRecord.listen(
      (record) =>
          records.add((record.message, record.error, record.stackTrace)),
    );

    db = BoltzSwapsDatabase(NativeDatabase.memory());

    addTearDown(() async {
      await sub.cancel();
      await realLogger.flush();
      await db.close();
      swapsLog = previousSwapsLog;
      log = previousLogger;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });
  });

  SwapModel lnReceive(String id, Network network) => SwapModel.lnReceive(
    id: id,
    type: SwapType.lightningToBitcoin.name,
    status: SwapStatus.pending.name,
    network: network.persistenceCode,
    keyIndex: 0,
    creationTime: 0,
    receiveWalletId: 'public-wallet',
    invoice: 'public-invoice',
  );

  test('deleteFromSecureStorage redacts swap id when keeping unproven legacy blob and preserves blob', () async {
    const canarySwapId = 'cnry8001swap';
    const legacyKey = 'swap_$canarySwapId';
    final keychain = ReproKeychainBackend();
    final storage = SwapStorage(
      rows: DriftSwapRowStore(db),
      secrets: keychain.capability,
    );

    await storage.store(lnReceive(canarySwapId, BitcoinNetwork.mainnet));
    await storage.store(lnReceive(canarySwapId, LiquidNetwork.mainnet));
    keychain.values['swap_bitcoinMainnet_$canarySwapId'] = 'bitcoin-blob';
    keychain.values[legacyKey] = 'legacy-json';

    await storage.deleteFromSecureStorage(BitcoinNetwork.mainnet, canarySwapId);
    await realLogger.flush();

    expect(
      keychain.values.containsKey('swap_bitcoinMainnet_$canarySwapId'),
      isFalse,
    );
    expect(keychain.values[legacyKey], 'legacy-json');

    final persisted = realLogger.logsFile.readAsStringSync();
    final allText = [
      for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
      ...reporter.reports,
      persisted,
    ].join('\n');

    expect(allText, isNot(contains(canarySwapId)));

    const expected =
        'SWAPS: op=swap_storage action=delete_legacy_blob '
        'outcome=kept_unproven_owner network=bitcoinMainnet ownerCount=2';
    expect(records.map((r) => r.$1).join('\n'), contains(expected));
    expect(persisted, contains(expected));
    expect(reporter.reports, isEmpty);
  });

  test(
    'deleteFromSecureStorage redacts raw exception and swap id on delete error',
    () async {
      const canarySwapId = 'cnry8002swap';
      const canaryError = 'canary-raw-storage-error-8003';
      final rows = _MockSwapRowStore();
      when(() => rows.fetchNetworkCodes(canarySwapId))
          .thenThrow(const SocketException(canaryError));

      final keychain = ReproKeychainBackend();
      final storage = SwapStorage(rows: rows, secrets: keychain.capability);

      await storage.deleteFromSecureStorage(
        BitcoinNetwork.mainnet,
        canarySwapId,
      );
      await realLogger.flush();

      final persisted = realLogger.logsFile.readAsStringSync();
      final allText = [
        for (final r in records) '${r.$1}\n${r.$2}\n${r.$3}',
        ...reporter.reports,
        persisted,
      ].join('\n');

      expect(allText, isNot(contains(canarySwapId)));
      expect(allText, isNot(contains(canaryError)));

      const expected =
          'SWAPS: op=swap_storage action=delete_secure_storage '
          'outcome=failed network=bitcoinMainnet category=network';
      expect(records.map((r) => r.$1).join('\n'), contains(expected));
      expect(persisted, contains(expected));
      expect(reporter.reports, isEmpty);
    },
  );
}
