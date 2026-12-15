import 'dart:async';

import 'package:bull_tor/tor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/src/privacy/onion_setup.dart';

final class _Tor extends Mock implements EmbeddedTor {}

final _ready = TorReady(
  TorRoute(
    source: TorSource.embedded,
    endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
    evidence: TorReadinessEvidence.embeddedBootstrap,
  ),
);
const _offline = TorUnavailable(
  source: TorSource.embedded,
  failure: TorBootstrapTimeoutFailure(),
);
const _address = (url: 'example.onion:50001', enableSsl: false);

void main() {
  late _Tor tor;
  late StreamController<TorConnectionState> connection;

  setUp(() {
    tor = _Tor();
    connection = StreamController.broadcast(sync: true);
    when(() => tor.states).thenAnswer((_) => connection.stream);
    addTearDown(connection.close);
  });

  test('Electrum completes while Mempool is still being checked', () async {
    when(tor.ensureReady).thenAnswer((_) async => _ready);
    final mempool = Completer<OnionCheck>();
    final electrum = Completer<OnionCheck>();
    final setup = OnionSetup(
      tor,
      {
        OnionService.electrum: StagedOnion(
          _address,
          'electrum',
          () => electrum.future,
          () async => true,
        ),
        OnionService.mempool: StagedOnion(
          _address,
          'mempool',
          () => mempool.future,
          () async => true,
        ),
      },
      (_, _) async => true,
      (_, _, _) async => null,
    );
    addTearDown(setup.close);
    final running = setup.start(after: Future.value());
    try {
      electrum.complete(OnionCheck.verified);
      await Future<void>.delayed(Duration.zero);
      expect(setup.current.servers.map((server) => server.check), [
        OnionCheck.verified,
        OnionCheck.pending,
      ]);
    } finally {
      mempool.complete(OnionCheck.unreachable);
      await running;
    }
    expect(setup.current.phase, OnionSetupPhase.serverFailed);
  });

  test(
    'Tor failure blocks both actions and skips owner checks; retry verifies',
    () async {
      when(tor.ensureReady).thenAnswer((_) async => _offline);
      when(tor.retry).thenAnswer((_) async => _ready);
      final probe = Completer<OnionCheck>();
      final receipts = <OnionService>[];
      final setup = OnionSetup(
        tor,
        {
          OnionService.electrum: StagedOnion(
            _address,
            'electrum',
            () => probe.future,
            () async => true,
          ),
        },
        (service, address) async {
          if (address == null) receipts.add(service);
          return true;
        },
        (_, _, _) async => null,
      );
      addTearDown(setup.close);
      expect(setup.current.phase, OnionSetupPhase.connecting);
      expect(setup.current.allowsWalletActions, isFalse);
      await setup.start(after: Future.value());
      expect(setup.current.phase, OnionSetupPhase.torFailed);
      expect(setup.current.allowsWalletActions, isFalse);
      expect(receipts, isEmpty);
      final verifying = setup.states.firstWhere(
        (s) => s.phase == OnionSetupPhase.verifying,
      );
      final retried = setup.retry();
      expect((await verifying).allowsWalletActions, isTrue);
      probe.complete(OnionCheck.verified);
      await retried;
      expect(setup.current.phase, OnionSetupPhase.connected);
      expect(receipts, [OnionService.electrum]);
      connection.add(_offline);
      expect(setup.current.allowsWalletActions, isFalse);
    },
  );

  test('retry keeps verified services and explicit default removes only its target', () async {
    when(tor.ensureReady).thenAnswer((_) async => _ready);
    var electrumChecks = 0;
    var mempoolChecks = 0;
    var electrumRemovals = 0;
    final setup = OnionSetup(
      tor,
      {
        OnionService.electrum: StagedOnion(
          _address,
          'electrum',
          () async {
            electrumChecks++;
            return OnionCheck.wrongNetwork;
          },
          () async {
            electrumRemovals++;
            return true;
          },
        ),
        OnionService.mempool: StagedOnion(_address, 'mempool', () async {
          mempoolChecks++;
          return OnionCheck.verified;
        }, () async => fail('Removing Electrum must not remove Mempool')),
      },
      (_, _) async => true,
      (_, _, _) async => null,
    );
    addTearDown(setup.close);
    await setup.start(after: Future.value());
    expect(setup.current.phase, OnionSetupPhase.serverFailed);
    expect(setup.current.allowsWalletActions, isTrue);
    await setup.retry();
    expect(electrumChecks, 2);
    expect(mempoolChecks, 1);
    expect(electrumRemovals, 0);
    expect(await setup.useDefault(OnionService.electrum), isTrue);
    expect(electrumRemovals, 1);
    expect(setup.current.phase, OnionSetupPhase.connected);
  });
}
