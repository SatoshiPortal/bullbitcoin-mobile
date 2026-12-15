import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:bull_reporting/statistics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

final class CountingNetwork implements StatisticsNetwork {
  int reads = 0;

  @override
  Stream<bool> get changes => const Stream.empty();

  @override
  Future<bool> isMainnet() async {
    reads++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an invalid consent marker is still prior-install evidence', () async {
    final directory = await Directory.systemTemp.createTemp(
      'statistics-marker-',
    );
    addTearDown(() => directory.delete(recursive: true));
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final statistics = Statistics.instance;
    expect(await statistics.hasStoredConsentMarker(), isFalse);
    await File('${directory.path}/statistics_consent.v1')
        .writeAsString('invalid');
    expect(await statistics.hasStoredConsentMarker(), isTrue);
    expect(await statistics.initialize(), isFalse);
  });

  test(
    'finishing setup waits for the consent write and can retry a failed write',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'statistics-finish-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = Completer<String>();
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) => path.future);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final statistics = Statistics.instance;
      final write = statistics.setEnabled(true);
      final finish = statistics.finishConsentWrite();
      expect(finish, same(write));
      final blocker = await File('${directory.path}/blocked').create();
      path.complete(blocker.path);
      expect(await finish, isFalse);
      expect(statistics.enabled, isFalse);

      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      expect(await statistics.finishConsentWrite(), isTrue);
      expect(statistics.enabled, isTrue);
      expect(await statistics.setEnabled(false), isTrue);
    },
  );

  test(
    'debug initialization does not consult or initialize statistics',
    () async {
      expect(kReleaseMode, isFalse);
      final network = CountingNetwork();
      await Statistics.instance.start(
        dsn: 'http://public@127.0.0.1:1/1',
        network: network,
      );
      expect(network.reads, 0);
    },
  );
}
