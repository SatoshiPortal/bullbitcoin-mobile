import 'dart:async';
import 'dart:convert';

import 'package:exchange/exchange.dart';
import 'package:exchange/setup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

enum _Boundary {
  journal,
  notifications,
  mainnet,
  testnet,
  regtest,
  cookies,
  complete,
}

class _Store implements ExchangeCredentials {
  final List<ExchangeEnvironment> deletions = [];
  final Set<ExchangeEnvironment> remaining = {...ExchangeEnvironment.values};
  String? preference;
  _Boundary? failure;
  bool environmentFails = false;
  Future<void> Function()? disconnect;
  Future<void> Function()? beforeRead;

  _Store({required bool? enabled, required bool pending})
    : preference = jsonEncode({'enabled': enabled, 'signOutPending': pending});

  Object? get saved => jsonDecode(preference ?? '{}');

  ExchangeAccessLifecycle open() => ExchangeAccessLifecycle.open(
    apiKeyRepository: this,
    readEnvironment: () async {
      if (environmentFails) throw const _FixtureFailure();
      return ExchangeEnvironment.testnet;
    },
    platformAllowed: () async => true,
    disconnectNotifications: () async {
      if (failure == _Boundary.notifications) throw const _FixtureFailure();
      await disconnect?.call();
    },
    clearCookies: () async {
      if (failure == _Boundary.cookies) throw const _FixtureFailure();
    },
    readPreference: () async {
      await beforeRead?.call();
      return preference;
    },
    writePreference: (encoded) async {
      final pending = switch (jsonDecode(encoded)) {
        {'signOutPending': true} => true,
        _ => false,
      };
      if (failure == (pending ? _Boundary.journal : _Boundary.complete)) {
        return false;
      }
      preference = encoded;
      return true;
    },
  );

  @override
  Future<Result<String?, ExchangeFailure>> readActiveApiKey({
    required ExchangeEnvironment environment,
  }) async => const Ok(null);

  @override
  Future<Result<void, ExchangeFailure>> saveApiKey(
    ExchangeApiKey apiKey, {
    required ExchangeEnvironment environment,
  }) async => throw StateError('Unexpected credential write');

  @override
  Future<Result<void, ExchangeFailure>> deleteApiKey({
    required ExchangeEnvironment environment,
  }) async {
    deletions.add(environment);
    if (failure ==
        switch (environment) {
          ExchangeEnvironment.mainnet => _Boundary.mainnet,
          ExchangeEnvironment.testnet => _Boundary.testnet,
          ExchangeEnvironment.regtest => _Boundary.regtest,
        }) {
      return const Err(ExchangeApiKeyDeleteFailure());
    }
    remaining.remove(environment);
    return const Ok(null);
  }
}

class _FixtureFailure implements Exception {
  const _FixtureFailure();
}

void main() {
  for (final (label, stored, resolveFirst) in [
    (
      'explicitly off at startup',
      '{"enabled":false,"signOutPending":false}',
      false,
    ),
    (
      'explicitly off after resolve',
      '{"enabled":false,"signOutPending":false}',
      true,
    ),
    ('unset at startup', '{"enabled":null,"signOutPending":false}', false),
    ('corrupt at startup', 'invalid journal', false),
    ('corrupt after resolve', 'invalid journal', true),
  ]) {
    test(
      'logout clears credentials without enabling Exchange: $label',
      () async {
        final store = _Store(enabled: null, pending: false)
          ..preference = stored;
        final lifecycle = store.open();
        if (resolveFirst) {
          final resolved = await lifecycle.resolve();
          expect(
            resolved,
            stored == 'invalid journal' ? isA<Err>() : isA<Ok>(),
          );
        }
        final logout = lifecycle.signOut();
        expect(lifecycle.current, isA<ExchangeAccessSignOutIncomplete>());
        expect(await logout, isA<Ok>());
        expect(store.deletions, ExchangeEnvironment.values);
        expect(store.remaining, isEmpty);
        expect(lifecycle.current, const ExchangeAccessDisabled());
        expect(store.saved, {'enabled': false, 'signOutPending': false});
      },
    );
  }

  for (final resolving in [false, true]) {
    test(
      'an unresolved logout preserves pending disable (resolving=$resolving)',
      () async {
        final store = _Store(enabled: false, pending: true);
        final readEntered = Completer<void>();
        final releaseRead = Completer<void>();
        if (resolving) {
          store.beforeRead = () {
            if (!readEntered.isCompleted) readEntered.complete();
            return releaseRead.future;
          };
        }
        final lifecycle = store.open();
        final startup = resolving ? lifecycle.resolve() : null;
        if (resolving) await readEntered.future;
        final logout = lifecycle.signOut();
        expect(lifecycle.current, isA<ExchangeAccessSignOutIncomplete>());
        await Future<void>.delayed(Duration.zero);
        final beforeRelease = store.saved;
        releaseRead.complete();
        await startup;
        final outcome = await logout;
        expect(outcome, isA<Ok>());
        if (resolving) {
          expect(beforeRelease, {'enabled': false, 'signOutPending': true});
        }
        expect(lifecycle.current, const ExchangeAccessDisabled());
        expect(store.saved, {'enabled': false, 'signOutPending': false});
      },
    );
  }

  for (final target in ExchangeCleanupTarget.values) {
    final enabled = target == ExchangeCleanupTarget.signedOut;
    final settled = enabled
        ? const ExchangeAccessSignedOut(ExchangeEnvironment.testnet)
        : const ExchangeAccessDisabled();

    for (final boundary in _Boundary.values) {
      test('$target recovers after $boundary fails', () async {
        final store = _Store(enabled: true, pending: false)..failure = boundary;
        final lifecycle = store.open();
        expect(await lifecycle.resolve(), isA<Ok>());
        final outcome = await (enabled
            ? lifecycle.signOut()
            : lifecycle.disableAccess());
        expect(outcome, isA<Err>());
        expect(lifecycle.current, ExchangeAccessSignOutIncomplete(target));
        expect(store.deletions, ExchangeEnvironment.values);
        store.failure = null;
        if (boundary == _Boundary.journal) {
          // No durable intent was acknowledged; in-process retry retains it.
          expect(await lifecycle.resolve(), isA<Ok>());
          expect(lifecycle.current, settled);
        } else {
          expect(store.saved, {'enabled': enabled, 'signOutPending': true});
          final restarted = store.open();
          expect(await restarted.resolve(), isA<Ok>());
          expect(restarted.current, settled);
        }
        expect(store.remaining, isEmpty);
        expect(store.saved, {'enabled': enabled, 'signOutPending': false});
        final completedRestart = store.open();
        final deletions = store.deletions.length;
        expect(await completedRestart.resolve(), isA<Ok>());
        expect(completedRestart.current, settled);
        expect(store.deletions, hasLength(deletions));
      });
    }
  }

  test('legacy null pending target remains disabled on restart', () async {
    final store = _Store(enabled: null, pending: true);
    final lifecycle = store.open();
    expect(await lifecycle.resolve(), isA<Ok>());
    expect(lifecycle.current, const ExchangeAccessDisabled());
    expect(store.saved, {'enabled': false, 'signOutPending': false});
  });

  test('unreadable completion environment keeps logout pending', () async {
    final store = _Store(enabled: true, pending: false);
    final lifecycle = store.open();
    expect(await lifecycle.resolve(), isA<Ok>());
    store.environmentFails = true;
    expect(await lifecycle.signOut(), isA<Err>());
    expect(
      lifecycle.current,
      const ExchangeAccessSignOutIncomplete(ExchangeCleanupTarget.signedOut),
    );
    expect(store.saved, {'enabled': true, 'signOutPending': true});
    store.environmentFails = false;
    expect(await lifecycle.resolve(), isA<Ok>());
    expect(
      lifecycle.current,
      const ExchangeAccessSignedOut(ExchangeEnvironment.testnet),
    );
  });

  for (final disableFirst in [false, true]) {
    test('disable wins when disableFirst=$disableFirst', () async {
      final entered = Completer<void>();
      final resume = Completer<void>();
      final store = _Store(enabled: true, pending: false)
        ..disconnect = () async {
          if (!entered.isCompleted) entered.complete();
          await resume.future;
        };
      final lifecycle = store.open();
      expect(await lifecycle.resolve(), isA<Ok>());
      final first = disableFirst
          ? lifecycle.disableAccess()
          : lifecycle.signOut();
      await entered.future;
      final second = disableFirst
          ? lifecycle.signOut()
          : lifecycle.disableAccess();
      expect(lifecycle.current, const ExchangeAccessSignOutIncomplete());
      expect(await lifecycle.enable(), isA<Err>());
      expect(await lifecycle.enable(forSupport: true), isA<Err>());
      resume.complete();
      expect(await first, disableFirst ? isA<Ok>() : isA<Err>());
      expect(await second, isA<Ok>());
      expect(lifecycle.current, const ExchangeAccessDisabled());
      expect(store.saved, {'enabled': false, 'signOutPending': false});
      expect(store.remaining, isEmpty);
    });
  }
}
