import 'dart:async';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/setup.dart' show WarmableRecoverBullRoutePort;
import 'package:bull_tor/tor.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:preferences/testing.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:settings/testing.dart';

class _Settings extends Mock implements Preferences {}

class _Embedded extends Mock implements EmbeddedTor {}

class _Tor extends Mock implements Tor {}

void main() {
  late _Embedded embedded;
  late _Tor tor;

  setUp(() {
    embedded = _Embedded();
    tor = _Tor();
  });

  WarmableRecoverBullRoutePort adapter({required bool useProxy}) {
    final settings = _Settings();
    when(settings.fetch).thenAnswer(
      (_) async => Ok(
        SettingsEntity(
          environment: Environment.mainnet,
          bitcoinUnit: BitcoinUnit.btc,
          currencyCode: 'USD',
          useTorProxy: useProxy,
          torProxyPort: 9151,
        ),
      ),
    );
    final database = PreferencesDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final value = RecoverBullSettingsAdapter(
      settings,
      PreferencesTesting.fromDao(PreferencesDao(database)).recoverBull,
      embedded,
      tor,
    );
    addTearDown(value.close);
    final RecoverBullRoutePort route = value;
    expect(route, isA<WarmableRecoverBullRoutePort>());
    return route as WarmableRecoverBullRoutePort;
  }

  test(
    'advanced SOCKS5 skips embedded warmup and does not probe the proxy',
    () async {
      await adapter(useProxy: true).warmUp();
      verifyZeroInteractions(embedded);
      verifyZeroInteractions(tor);
    },
  );

  test(
    'two openings share a pending embedded bootstrap without opening a session',
    () async {
      final ready = Completer<TorConnectionState>();
      when(embedded.ensureReady).thenAnswer((_) => ready.future);
      final route = adapter(useProxy: false);
      final first = route.warmUp();
      try {
        final second = route.warmUp();
        await pumpEventQueue();
        verify(embedded.ensureReady).called(1);
        verifyNever(() => embedded.sessions);
        verifyZeroInteractions(tor);
        ready.complete(const TorStopped(TorSource.embedded));
        await second;
      } finally {
        if (!ready.isCompleted) {
          ready.complete(const TorStopped(TorSource.embedded));
        }
        await first;
      }
    },
  );
}
