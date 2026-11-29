import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:primitives/primitives.dart';
import 'package:test/test.dart';
import 'package:sync/sync.dart';
import 'package:sync/src/data/write/writer_lock.dart';
import 'package:sync/src/data/lease_diagnostics.dart';

final _key = WalletKey(id: 'lock-test', network: LiquidNetwork.testnet);

void _holder((String, SendPort) args) async {
  final commands = ReceivePort();
  final acquired = WriterLock.acquire(args.$1, _key);
  switch (acquired) {
    case Err():
      args.$2.send('busy');
      commands.close();
    case Ok(:final value):
      args.$2.send(commands.sendPort);
      await commands.first;
      value.release();
      args.$2.send('released');
  }
}

void _walletWriter((String, String, SendPort) args) async {
  final commands = ReceivePort();
  final acquired = await WriterLock.acquireWriter(
    args.$1,
    WalletKey(id: args.$2, network: BitcoinNetwork.testnet),
    diagnostics: LeaseDiagnostics(
      role: LeaseRole.writer,
      intent: LeaseIntent.sync,
    ),
  );
  switch (acquired) {
    case Err():
      args.$3.send('busy');
      commands.close();
    case Ok(:final value):
      args.$3.send(commands.sendPort);
      await commands.first;
      value.release();
      args.$3.send('released');
  }
}

void main() {
  late Directory directory;
  setUp(() {
    directory = Directory.systemTemp.createTempSync('writer-lock-');
  });
  tearDown(() {
    directory.deleteSync(recursive: true);
  });

  test('writer then reader: worker excludes parent hydration', () async {
    final messages = ReceivePort();
    final iterator = StreamIterator(messages);
    final isolate = await Isolate.spawn(_holder, (
      directory.path,
      messages.sendPort,
    ));
    addTearDown(() {
      isolate.kill(priority: Isolate.immediate);
      messages.close();
    });
    expect(await iterator.moveNext(), isTrue);
    final command = iterator.current as SendPort;
    final watch = Stopwatch()..start();
    final blocked = WriterLock.acquire(directory.path, _key);
    expect(blocked, isA<Err<WriterLock, SyncFailure>>());
    expect((blocked as Err).failure, isA<SyncBusyFailure>());
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    command.send('release');
    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current, 'released');
    final acquired = WriterLock.acquire(directory.path, _key) as Ok;
    (acquired.value as WriterLock).release();
    await iterator.cancel();
  });

  test('reader then writer: parent hydration excludes worker', () async {
    final reader = WriterLock.acquire(directory.path, _key) as Ok;
    final messages = ReceivePort();
    await Isolate.spawn(_holder, (directory.path, messages.sendPort));
    expect(await messages.first, 'busy');
    (reader.value as WriterLock).release();
    messages.close();
  });

  test(
    'kill holder fails closed until process exit (sqlite3 finalizer pin)',
    () async {
      final messages = ReceivePort();
      final exited = ReceivePort();
      final isolate = await Isolate.spawn(_holder, (
        directory.path,
        messages.sendPort,
      ), onExit: exited.sendPort);
      expect(await messages.first, isA<SendPort>());
      isolate.kill(priority: Isolate.immediate);
      await exited.first;
      final blocked = WriterLock.acquire(directory.path, _key) as Err;
      expect(blocked.failure, isA<SyncBusyFailure>());
      messages.close();
      exited.close();
    },
  );

  test('writer tries acquisition after its final delayed wakeup', () async {
    final held = WriterLock.acquire(directory.path, _key) as Ok;
    final holder = held.value as WriterLock;
    addTearDown(holder.release);
    final result = await runZoned(
      () => WriterLock.acquireWriter(
        directory.path,
        _key,
        diagnostics: LeaseDiagnostics(
          role: LeaseRole.writer,
          intent: LeaseIntent.sync,
        ),
      ),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) =>
            parent.createTimer(zone, duration, () {
              // Model a delayed scheduler waking after the budget, with the
              // holder released before the waiter resumes its final attempt.
              sleep(WriterLock.writerWaitLimit);
              holder.release();
              callback();
            }),
      ),
    );
    if (result case Ok(:final value)) addTearDown(value.release);
    expect(result, isA<Ok<WriterLock, SyncFailure>>());
  });

  test('a released holder cannot release a replacement lease', () {
    final first = WriterLock.acquire(directory.path, _key) as Ok;
    final original = first.value as WriterLock;
    original.release();
    original.release();

    final second = WriterLock.acquire(directory.path, _key) as Ok;
    final replacement = second.value as WriterLock;
    addTearDown(replacement.release);
    original.release();

    final blocked = WriterLock.acquire(directory.path, _key) as Err;
    expect(blocked.failure, isA<SyncBusyFailure>());
    replacement.release();
    final third = WriterLock.acquire(directory.path, _key) as Ok;
    (third.value as WriterLock).release();
  });

  test(
    'five bitcoin wallets hold their writer locks at once in separate isolates',
    () async {
      final ids = [for (var i = 0; i < 5; i++) 'concurrent-$i'];
      final inboxes = <StreamIterator<Object?>>[];
      final commands = <SendPort>[];
      for (final id in ids) {
        final messages = ReceivePort();
        final inbox = StreamIterator<Object?>(messages);
        final isolate = await Isolate.spawn(_walletWriter, (
          directory.path,
          id,
          messages.sendPort,
        ));
        addTearDown(() async {
          isolate.kill(priority: Isolate.immediate);
          await inbox.cancel();
        });
        inboxes.add(inbox);
        expect(await inbox.moveNext(), isTrue);
        expect(inbox.current, isA<SendPort>(), reason: id);
        commands.add(inbox.current as SendPort);
      }

      for (final id in ids) {
        final held = WriterLock.acquire(
          directory.path,
          WalletKey(id: id, network: BitcoinNetwork.testnet),
        );
        expect(held, isA<Err<WriterLock, SyncFailure>>(), reason: id);
        expect((held as Err).failure, isA<SyncBusyFailure>(), reason: id);
      }
      final unrelated = WriterLock.acquire(
        directory.path,
        WalletKey(id: 'concurrent-other', network: BitcoinNetwork.testnet),
      );
      expect(unrelated, isA<Ok<WriterLock, SyncFailure>>());
      ((unrelated as Ok).value as WriterLock).release();

      for (final command in commands) {
        command.send('release');
      }
      for (final inbox in inboxes) {
        expect(await inbox.moveNext(), isTrue);
        expect(inbox.current, 'released');
      }
    },
  );
}
