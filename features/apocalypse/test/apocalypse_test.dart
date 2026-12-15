import 'dart:async';
import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

final class _ThrowPrefs extends InMemorySharedPreferencesAsync {
  final String? throwOnKey;

  _ThrowPrefs([this.throwOnKey]) : super.empty();

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) async {
    if (throwOnKey == null || key == throwOnKey) {
      throw Exception('secret_pref_failure');
    }
    return super.getBool(key, options);
  }
}

final class _CountPrefs extends InMemorySharedPreferencesAsync {
  int reads = 0;

  _CountPrefs(super.data) : super.withData();

  @override
  Future<bool?> getBool(String key, SharedPreferencesOptions options) {
    reads++;
    return super.getBool(key, options);
  }
}

void main() {
  SharedPreferencesAsyncPlatform? previousPreferences;

  setUp(() {
    previousPreferences = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  tearDown(() => SharedPreferencesAsyncPlatform.instance = previousPreferences);

  Future<String> serve(FutureOr<void> Function(HttpRequest) handler) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) => unawaited(Future.sync(() => handler(req))));
    return 'http://127.0.0.1:${server.port}/status';
  }

  void reply(HttpRequest r, String body, [int code = HttpStatus.ok]) {
    r.response
      ..statusCode = code
      ..write(body);
    unawaited(r.response.close());
  }

  ApocalypseState s(bool on, int? last, {bool preparing = false}) =>
      ApocalypseState(
        applies: true,
        on: on,
        preparing: preparing,
        lastSeen: last,
      );

  test('1 turns on, 1 after turnOff stays off, 0 then 1 restores, 0 never turns off', () async {
    var body = '1';
    final url = await serve((r) => reply(r, body));
    final a = Apocalypse.open(applies: () async => true, url: url);
    expect(await a.refresh(), s(true, 1));
    await a.turnOff();
    expect(a.state.value, s(false, 1));
    expect(await a.refresh(), s(false, 1));
    body = '0';
    expect(await a.refresh(), s(false, 0));
    body = '1';
    expect(await a.refresh(), s(true, 1));
    body = '0';
    expect(await a.refresh(), s(true, 0));
  });

  test('unreachable leaves state unchanged and persisted state survives new instance', () async {
    var status = HttpStatus.ok;
    var body = '1';
    final url = await serve((r) => reply(r, body, status));
    final first = Apocalypse.open(applies: () async => true, url: url);
    await first.refresh();
    await first.turnOff();
    status = HttpStatus.notFound;
    expect(await first.refresh(), s(false, 1));

    status = HttpStatus.ok;
    final second = Apocalypse.open(applies: () async => true, url: url);
    expect(await second.refresh(), s(false, 1));
    body = '0';
    expect(await second.refresh(), s(false, 0));
    body = '1';
    expect(await second.refresh(), s(true, 1));
    status = HttpStatus.notFound;
    final third = Apocalypse.open(applies: () async => true, url: url);
    expect(await third.refresh(), s(true, 1));
  });

  test(
    'validates 0, 1, 1\\n and rejects invalid bodies, 404, timeout',
    () async {
      var status = HttpStatus.ok;
      var body = '0';
      var hang = false;
      final url = await serve((r) {
        if (!hang) reply(r, body, status);
      });
      final a = Apocalypse.open(
        applies: () async => true,
        url: url,
        timeout: const Duration(milliseconds: 500),
      );
      expect(await a.checkServerStatus(), ApocalypseServerStatus.online);
      expect(a.state.value.lastSeen, 0);
      body = '1\n';
      expect(await a.checkServerStatus(), ApocalypseServerStatus.online);
      expect(a.state.value, s(true, 1));
      for (final invalid in ['2', '', '11']) {
        body = invalid;
        expect(await a.checkServerStatus(), ApocalypseServerStatus.offline);
      }
      status = HttpStatus.notFound;
      body = '0';
      expect(await a.checkServerStatus(), ApocalypseServerStatus.offline);
      hang = true;
      expect(await a.checkServerStatus(), ApocalypseServerStatus.offline);
      expect(a.state.value, s(true, 1));
    },
  );

  test('concurrent refresh calls share one HTTP request', () async {
    var requests = 0;
    final gate = Completer<void>();
    final url = await serve((r) async {
      requests++;
      await gate.future;
      reply(r, '1');
    });
    final a = Apocalypse.open(applies: () async => true, url: url);
    final pending = Future.wait([a.refresh(), a.refresh()]);
    gate.complete();
    final states = await pending;
    expect((requests, states.every((s) => s.on)), (1, true));
  });

  test('notApplicable skips HTTP and sets applies false', () async {
    var requests = 0;
    final url = await serve((r) {
      requests++;
      reply(r, '');
    });
    final a = Apocalypse.open(applies: () async => false, url: url);
    expect(await a.checkServerStatus(), ApocalypseServerStatus.notApplicable);
    final state = await a.refresh();
    expect((state.applies, state.active, requests), (false, false, 0));
  });

  test('dismissWarning hides warning until opened clears it', () async {
    var hits = 0;
    final url = await serve((r) {
      hits++;
      reply(r, '1');
    });
    final a = Apocalypse.open(applies: () async => true, url: url);
    expect((await a.opened(), a.warningDismissed.value), (s(true, 1), false));
    a.dismissWarning();
    expect(a.warningDismissed.value, isTrue);
    await a.refresh();
    expect((a.warningDismissed.value, hits), (true, 2));
    final next = a.opened();
    expect(a.warningDismissed.value, isFalse);
    expect((await next, hits), (s(true, 1), 3));
  });

  test('sendingOff is true after canary 1, false after turnOff, and false when not applicable', () async {
    var body = '1';
    var applies = true;
    final url = await serve((r) => reply(r, body));
    final a = Apocalypse.open(applies: () async => applies, url: url);
    final events = <bool>[];
    a.sendingOff.addListener(() => events.add(a.sendingOff.value));

    expect(a.sendingOff.value, isFalse);
    await a.refresh();
    expect(a.sendingOff.value, isTrue);

    await a.turnOff();
    expect(a.sendingOff.value, isFalse);

    body = '0';
    await a.refresh();
    body = '1';
    await a.refresh();
    expect(a.sendingOff.value, isTrue);

    applies = false;
    await a.refresh();
    expect(a.sendingOff.value, isFalse);
    expect(events, [true, false, true, false]);
  });

  test(
    'canary 1 activates sendingOff and later refresh reading 0 keeps it on',
    () async {
      var body = '0';
      final url = await serve((r) => reply(r, body));
      final a = Apocalypse.open(applies: () async => true, url: url);
      expect(await a.refresh(), s(false, 0));
      expect((a.state.value.active, a.sendingOff.value), (false, false));
      body = '1';
      expect(await a.refresh(), s(true, 1));
      expect((a.state.value.active, a.sendingOff.value), (true, true));
      body = '0';
      expect(await a.refresh(), s(true, 0));
      expect((a.state.value.active, a.sendingOff.value), (true, true));
    },
  );

  Future<(String, Completer<void>)> stalledServe(
    String body, {
    Completer<void>? hit,
  }) async {
    final gate = Completer<void>();
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    final url = await serve((r) async {
      if (hit != null && !hit.isCompleted) hit.complete();
      await gate.future;
      reply(r, body);
    });
    return (url, gate);
  }

  test(
    'cold start saved on with stalled canary sets sendingOff first',
    () async {
      await SharedPreferencesAsync().setBool('apocalypse.on', true);
      final hit = Completer<void>();
      final (url, gate) = await stalledServe('0', hit: hit);
      final a = Apocalypse.open(applies: () async => true, url: url);
      final opening = a.opened();
      expect((await a.sendingOffNow(), a.sendingOff.value), (true, true));
      await hit.future;
      expect((await a.sendingOffNow(), a.sendingOff.value), (true, true));
      gate.complete();
      await opening;
    },
  );

  test(
    'opened loads saved mode before stalled canary without sendingOffNow',
    () async {
      await SharedPreferencesAsync().setBool('apocalypse.on', true);
      final hit = Completer<void>();
      final (url, gate) = await stalledServe('0', hit: hit);
      final a = Apocalypse.open(applies: () async => true, url: url);
      final opening = a.opened();
      try {
        await hit.future;
        expect(a.sendingOff.value, isTrue);
      } finally {
        gate.complete();
        await opening;
      }
    },
  );

  test('sendingOffNow is false when saved mode is off', () async {
    await SharedPreferencesAsync().setBool('apocalypse.on', false);
    final (url, gate) = await stalledServe('1');
    final a = Apocalypse.open(applies: () async => true, url: url);
    final opening = a.opened();
    expect((await a.sendingOffNow(), a.sendingOff.value), (false, false));
    gate.complete();
    await opening;
  });

  test(
    'sendingOffNow fails closed on preference error without logging error text',
    () async {
      final prevPrint = debugPrint;
      debugPrint = (_, {wrapWidth}) {};
      final dir = await Directory.systemTemp.createTemp('apoc_pref_err_');
      log = Logger.replace(directory: dir);
      addTearDown(() async {
        debugPrint = prevPrint;
        await log.flush();
        await dir.delete(recursive: true);
      });
      SharedPreferencesAsyncPlatform.instance = _ThrowPrefs();

      var applies = true;
      final a = Apocalypse.open(applies: () async => applies);
      expect((await a.sendingOffNow(), a.sendingOff.value), (true, true));
      applies = false;
      expect(await a.sendingOffNow(), isFalse);

      var bApplies = false;
      final b = Apocalypse.open(applies: () async => bApplies);
      expect((await b.sendingOffNow(), b.sendingOff.value), (false, false));
      bApplies = true;
      expect(await b.sendingOffNow(), isTrue);

      await log.flush();
      final rows = [for (final l in await log.readLogs()) l.split('\t')];
      expect(rows.where((c) => c[1] == 'WARNING'), isNotEmpty);
      expect(
        rows.expand((c) => c).join().contains('secret_pref_failure'),
        isFalse,
      );
    },
  );

  test('saved mode is loaded once across calls', () async {
    final prefs = _CountPrefs({'apocalypse.on': true});
    SharedPreferencesAsyncPlatform.instance = prefs;
    final (url, gate) = await stalledServe('1');
    final a = Apocalypse.open(applies: () async => true, url: url);
    expect(await Future.wait([a.sendingOffNow(), a.sendingOffNow()]), [
      true,
      true,
    ]);
    expect(await a.sendingOffNow(), isTrue);
    final opening = a.opened();
    expect(await a.sendingOffNow(), isTrue);
    expect(prefs.reads, 2);
    gate.complete();
    await opening;
  });

  test(
    'sendingOffNow re-evaluates applies without refresh when saved on',
    () async {
      await SharedPreferencesAsync().setBool('apocalypse.on', true);
      var applies = false;
      final a = Apocalypse.open(applies: () async => applies);
      expect(await a.sendingOffNow(), isFalse);
      applies = true;
      expect(await a.sendingOffNow(), isTrue);
      expect(a.state.value.applies, isFalse);
    },
  );

  test('turnOn sets preparing not on, activates receivingOff only, and survives restart', () async {
    final url = await serve((r) => reply(r, '0'));
    final a = Apocalypse.open(applies: () async => true, url: url);
    await a.turnOn();
    expect(a.state.value, s(false, null, preparing: true));
    expect(
      (
        a.state.value.active,
        a.sendingOff.value,
        a.receivingOff.value,
        await a.sendingOffNow(),
      ),
      (false, false, true, false),
    );

    final b = Apocalypse.open(applies: () async => true, url: url);
    expect(await b.refresh(), s(false, 0, preparing: true));
    expect(
      (
        b.state.value.preparing,
        b.state.value.on,
        b.state.value.active,
        b.sendingOff.value,
        b.receivingOff.value,
      ),
      (true, false, false, false, true),
    );
  });

  test('preparation stays true when refresh reads canary 0 and after restart followed by opened', () async {
    final url = await serve((r) => reply(r, '0'));
    final a = Apocalypse.open(applies: () async => true, url: url);
    await a.turnOn();
    await a.refresh();
    expect(
      (
        a.state.value.preparing,
        a.state.value.on,
        a.state.value.lastSeen,
        a.receivingOff.value,
        a.sendingOff.value,
      ),
      (true, false, 0, true, false),
    );

    final b = Apocalypse.open(applies: () async => true, url: url);
    await b.opened();
    expect(
      (
        b.state.value.preparing,
        b.state.value.on,
        b.state.value.lastSeen,
        b.receivingOff.value,
        b.sendingOff.value,
      ),
      (true, false, 0, true, false),
    );
  });

  test('canary 1 sets on with or without preparing and sets sendingOff, active and receivingOff true', () async {
    final url = await serve((r) => reply(r, '1'));
    final withoutPrep = Apocalypse.open(applies: () async => true, url: url);
    expect(await withoutPrep.refresh(), s(true, 1, preparing: false));
    expect(
      (
        withoutPrep.sendingOff.value,
        withoutPrep.state.value.active,
        withoutPrep.receivingOff.value,
      ),
      (true, true, true),
    );

    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final withPrep = Apocalypse.open(applies: () async => true, url: url);
    await withPrep.turnOn();
    expect(await withPrep.refresh(), s(true, 1, preparing: true));
    expect(
      (
        withPrep.sendingOff.value,
        withPrep.state.value.active,
        withPrep.receivingOff.value,
      ),
      (true, true, true),
    );
  });

  test('turnOff clears both on and preparing', () async {
    var body = '1';
    final url = await serve((r) => reply(r, body));
    final a = Apocalypse.open(applies: () async => true, url: url);
    await a.turnOn();
    await a.refresh();
    expect((a.state.value.on, a.state.value.preparing), (true, true));

    await a.turnOff();
    expect(a.state.value, s(false, 1, preparing: false));
    expect(
      (a.state.value.active, a.sendingOff.value, a.receivingOff.value),
      (false, false, false),
    );

    body = '0';
    final restarted = Apocalypse.open(applies: () async => true, url: url);
    expect(await restarted.refresh(), s(false, 0, preparing: false));
    expect(
      (restarted.sendingOff.value, restarted.receivingOff.value),
      (false, false),
    );
  });

  test(
    'failed read of preparing key gives preparing true while keeping on false',
    () async {
      final prevPrint = debugPrint;
      debugPrint = (_, {wrapWidth}) {};
      final dir = await Directory.systemTemp.createTemp('apoc_prep_err_');
      log = Logger.replace(directory: dir);
      addTearDown(() async {
        debugPrint = prevPrint;
        await log.flush();
        await dir.delete(recursive: true);
      });
      final prefs = _ThrowPrefs('apocalypse.preparing');
      await prefs.setBool(
        'apocalypse.on',
        false,
        const SharedPreferencesOptions(),
      );
      SharedPreferencesAsyncPlatform.instance = prefs;

      final a = Apocalypse.open(applies: () async => true);
      expect(await a.sendingOffNow(), isFalse);
      expect(
        (
          a.state.value.on,
          a.state.value.preparing,
          a.state.value.active,
          a.sendingOff.value,
          a.receivingOff.value,
        ),
        (false, true, false, false, true),
      );
    },
  );

  test('with applies false, receivingOff is false', () async {
    var applies = false;
    final url = await serve((r) => reply(r, '0'));
    final a = Apocalypse.open(applies: () async => applies, url: url);
    await a.turnOn();
    expect(a.state.value.preparing, isTrue);
    expect((a.receivingOff.value, a.sendingOff.value), (false, false));

    applies = true;
    await a.refresh();
    expect((a.receivingOff.value, a.sendingOff.value), (true, false));

    applies = false;
    await a.refresh();
    expect((a.receivingOff.value, a.sendingOff.value), (false, false));
  });
}
