import 'dart:async';
import 'dart:io';

import 'package:apocalypse/apocalypse.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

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

  ApocalypseState s(bool on, int? last) =>
      ApocalypseState(applies: true, on: on, lastSeen: last);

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
    final url = await serve((r) => reply(r, '1', status));
    final first = Apocalypse.open(applies: () async => true, url: url);
    await first.refresh();
    await first.turnOff();
    status = HttpStatus.notFound;
    expect(await first.refresh(), s(false, 1));

    status = HttpStatus.ok;
    final second = Apocalypse.open(applies: () async => true, url: url);
    expect(await second.refresh(), s(false, 1));
    await second.turnOn();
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

    await a.turnOn();
    expect(a.sendingOff.value, isTrue);

    applies = false;
    await a.refresh();
    expect(a.sendingOff.value, isFalse);
    expect(events, [true, false, true, false]);
  });

  test('turning on while canary reads 0 activates sendingOff and later refresh reading 0 keeps it on', () async {
    final url = await serve((r) => reply(r, '0'));
    final a = Apocalypse.open(applies: () async => true, url: url);
    expect(await a.refresh(), s(false, 0));
    expect((a.state.value.active, a.sendingOff.value), (false, false));
    await a.turnOn();
    expect(a.state.value, s(true, 0));
    expect((a.state.value.active, a.sendingOff.value), (true, true));
    expect(await a.refresh(), s(true, 0));
    expect((a.state.value.active, a.sendingOff.value), (true, true));
  });
}
