import 'dart:async';
import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  final printed = <String>[];
  final delays = <Duration>[];
  final ansi = RegExp(r'\x1B\[[0-9;]*m');
  var hits = 0;
  var url = '';

  setUp(() async {
    final prevPrefs = SharedPreferencesAsyncPlatform.instance;
    final prevPrint = debugPrint;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final dir = await Directory.systemTemp.createTemp('apoc_cold_');
    log = Logger.replace(directory: dir);
    printed.clear();
    delays.clear();
    hits = 0;
    debugPrint = (m, {wrapWidth}) => printed.add(m ?? '');
    addTearDown(() async {
      SharedPreferencesAsyncPlatform.instance = prevPrefs;
      debugPrint = prevPrint;
      await log.flush();
      await dir.delete(recursive: true);
    });
  });

  List<String> reads() => [
    for (final l in printed)
      if (l.contains('Apocalypse read '))
        l.replaceAll(ansi, '').split('\t').sublist(1, 3).join(':'),
  ];
  List<int> secs() => [for (final d in delays) d.inSeconds];
  Future<void> nap([int ms = 5]) =>
      Future<void>.delayed(Duration(milliseconds: ms));
  Future<void> until(bool Function() ok, [int postMs = 0]) async {
    while (!ok()) {
      await nap();
    }
    if (postMs > 0) await nap(postMs);
  }

  Future<Apocalypse> open({
    bool Function()? applies,
    (int, String) Function(int hit)? respond,
    FutureOr<void> Function(Duration)? onDelay,
  }) async {
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => s.close(force: true));
    s.listen((r) {
      ++hits;
      final (c, b) = respond?.call(hits) ?? (200, '1');
      r.response
        ..statusCode = c
        ..write(b);
      unawaited(r.response.close());
    });
    url = 'http://127.0.0.1:${s.port}/status';
    return Apocalypse.open(
      applies: () async => applies?.call() ?? true,
      url: url,
      delay: (d) async {
        delays.add(d);
        if (onDelay != null) await onDelay(d);
      },
    );
  }

  test('applies false then true turns on after 0 on retry', () async {
    await SharedPreferencesAsync().setInt('apocalypse.last_seen', 0);
    var applies = false;
    final a = await open(
      applies: () => applies,
      onDelay: (_) => applies = true,
    );
    expect(await a.opened(), const ApocalypseState.initial());
    await until(() => reads().length >= 2, 20);
    final st = a.state.value;
    expect((hits, st.applies, st.on, st.lastSeen), (1, true, true, 1));
    expect(secs(), [15]);
  });

  test('fetch fails twice then succeeds stops at 3 reads online', () async {
    final a = await open(respond: (h) => h < 3 ? (500, '') : (200, '1'));
    await a.opened();
    await until(() => reads().length >= 3, 20);
    expect((hits, a.state.value.on), (3, true));
    expect(secs(), [15, 30]);
    expect(reads().last, 'FINE:Apocalypse read online (attempt 3)');
  });

  test('always offline runs 4 reads and logs fine without url', () async {
    final a = await open(respond: (_) => (500, 'canary_secret'));
    await a.opened();
    await until(() => reads().length >= 4, 20);
    expect(hits, 4);
    expect(secs(), [15, 30, 60]);
    final rows = (await log.readLogs()).map((l) => l.split('\t'));
    expect(rows.map((c) => '${c[1]}:${c[2]}'), [
      for (var i = 1; i <= 4; i++) 'FINE:Apocalypse read offline (attempt $i)',
    ]);
    final flat = rows.expand((c) => c).join();
    expect(flat.contains(url) || flat.contains('canary'), isFalse);
  });

  test('online on first read does not retry', () async {
    final a = await open(respond: (_) => (200, '0'));
    await a.opened();
    await until(() => reads().isNotEmpty, 20);
    expect((hits, delays.isEmpty), (1, true));
    expect(reads(), ['FINE:Apocalypse read online (attempt 1)']);
  });

  test('refresh never retries', () async {
    final a = await open(respond: (_) => (500, ''));
    await a.refresh();
    await until(() => reads().isNotEmpty, 20);
    expect((hits, delays.isEmpty), (1, true));
    expect(reads(), ['FINE:Apocalypse read offline (attempt 1)']);
  });

  test('second opened cancels pending retries from first', () async {
    final gates = <Completer<void>>[];
    final a = await open(
      respond: (_) => (500, ''),
      onDelay: (_) => (gates..add(Completer<void>())).last.future,
    );
    await a.opened();
    await until(() => gates.isNotEmpty);
    await a.opened();
    await until(() => gates.length == 2);
    gates[0].complete();
    await nap(20);
    expect(hits, 2);
    for (var i = 1; i < 4; i++) {
      gates[i].complete();
      await until(() => hits == i + 2 && (i == 3 || gates.length == i + 2));
    }
    await until(() => reads().length >= 5, 20);
    expect((hits, gates.length), (5, 4));
  });

  test('cold start keeps saved preparing true when canary returns 0', () async {
    await SharedPreferencesAsync().setBool('apocalypse.preparing', true);
    final a = await open(respond: (_) => (200, '0'));
    final st = await a.opened();
    expect(
      (st.applies, st.on, st.preparing, st.lastSeen),
      (true, false, true, 0),
    );
    expect((a.sendingOff.value, a.receivingOff.value), (false, true));
  });
}
