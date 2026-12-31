import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:overview/overview.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart'
    show SwapServerConnection, SwapServerConnectionEvent;
import 'package:sync/sync.dart' show WalletKey;

void main() {
  final bitcoin = WalletKey(id: 'btc', network: BitcoinNetwork.regtest);
  final liquid = WalletKey(id: 'liquid', network: LiquidNetwork.regtest);

  group('HomeNetworkWarnings', () {
    late bool proxy;
    late int proxyReads;
    late Map<WalletKey, bool> online;
    late List<WalletKey> pings;
    late HomeNetworkWarnings warnings;

    setUp(() {
      proxy = false;
      proxyReads = 0;
      online = {};
      pings = [];
      warnings = HomeNetworkWarnings(
        serverOnline: (key) async {
          pings.add(key);
          return online[key] ?? false;
        },
        proxyNeedsAttention: () async {
          proxyReads++;
          return proxy;
        },
      );
    });

    Future<void> record(WalletKey key, {required bool success}) =>
        warnings.update(
          key: key,
          isLiquid: key.network is LiquidNetwork,
          success: success,
          isCurrent: () => true,
        );

    test('one failed sync shows nothing and pings no server', () async {
      await record(bitcoin, success: false);
      expect(warnings.visible(syncing: {}), isEmpty);
      expect(warnings.walletNotUpdated(syncing: {}), isFalse);
      expect(pings, isEmpty);
      expect(proxyReads, 0);
    });

    test(
      'an offline server after two failures shows only the server card',
      () async {
        await record(bitcoin, success: false);
        await record(bitcoin, success: false);
        expect(pings, [bitcoin]);
        expect(
          warnings.visible(syncing: {}).single.reason,
          ElectrumServerDown.bitcoin,
        );
        expect(warnings.walletNotUpdated(syncing: {}), isFalse);
      },
    );

    test(
      'an online server after two failures shows only the wallet card',
      () async {
        online[bitcoin] = true;
        await record(bitcoin, success: false);
        await record(bitcoin, success: false);
        expect(warnings.visible(syncing: {}), isEmpty);
        expect(warnings.walletNotUpdated(syncing: {}), isTrue);
        expect(proxyReads, 0);
      },
    );

    test('never both: an offline server hides the wallet card', () async {
      online[liquid] = true;
      for (final key in [bitcoin, bitcoin, liquid, liquid]) {
        await record(key, success: false);
      }
      expect(
        warnings.visible(syncing: {}).single.reason,
        ElectrumServerDown.bitcoin,
      );
      expect(warnings.walletNotUpdated(syncing: {}), isFalse);
      await record(bitcoin, success: true);
      expect(warnings.visible(syncing: {}), isEmpty);
      expect(warnings.walletNotUpdated(syncing: {}), isTrue);
    });

    test('a success clears both cards and a new streak starts over', () async {
      await record(bitcoin, success: false);
      await record(bitcoin, success: false);
      await record(bitcoin, success: true);
      await record(bitcoin, success: false);
      expect(warnings.visible(syncing: {}), isEmpty);
      expect(warnings.walletNotUpdated(syncing: {}), isFalse);
    });

    test('nothing shows for a wallet while it syncs', () async {
      online[liquid] = true;
      for (final key in [bitcoin, bitcoin, liquid, liquid]) {
        await record(key, success: false);
      }
      expect(warnings.visible(syncing: {bitcoin}), isEmpty);
      expect(warnings.walletNotUpdated(syncing: {bitcoin}), isTrue);
      expect(warnings.visible(syncing: {bitcoin, liquid}), isEmpty);
      expect(warnings.walletNotUpdated(syncing: {bitcoin, liquid}), isFalse);
    });

    test('both chains offline combine in one server card', () async {
      for (final key in [bitcoin, bitcoin, liquid, liquid]) {
        await record(key, success: false);
      }
      expect(
        warnings.visible(syncing: {}).single.reason,
        ElectrumServerDown.both,
      );
    });

    test('the proxy is checked only for an offline Bitcoin server', () async {
      proxy = true;
      await record(liquid, success: false);
      await record(liquid, success: false);
      expect(proxyReads, 0);
      expect(
        warnings.visible(syncing: {}).single.action,
        WalletWarningAction.electrumSettings,
      );
      await record(bitcoin, success: false);
      await record(bitcoin, success: false);
      expect(proxyReads, 1);
      expect(
        warnings.visible(syncing: {}).single.action,
        WalletWarningAction.torSettings,
      );
    });

    test(
      'a newer run drops the pending check but keeps the failure count',
      () async {
        final answer = Completer<bool>();
        warnings = HomeNetworkWarnings(
          serverOnline: (_) => answer.future,
          proxyNeedsAttention: () async => false,
        );
        await record(bitcoin, success: false);
        var current = true;
        final pending = warnings.update(
          key: bitcoin,
          isLiquid: false,
          success: false,
          isCurrent: () => current,
        );
        current = false;
        answer.complete(false);
        expect(await pending, isTrue);
        expect(warnings.visible(syncing: {}), isEmpty);
      },
    );

    test('retaining the defaults keeps a pending check', () async {
      final answer = Completer<bool>();
      warnings = HomeNetworkWarnings(
        serverOnline: (_) => answer.future,
        proxyNeedsAttention: () async => false,
      );
      await record(bitcoin, success: false);
      final pending = record(bitcoin, success: false);
      warnings.retain({bitcoin, liquid});
      answer.complete(false);
      await pending;
      expect(warnings.visible(syncing: {}), hasLength(1));
    });

    test('a new catalogue epoch drops a pending check', () async {
      final answer = Completer<bool>();
      warnings = HomeNetworkWarnings(
        serverOnline: (_) => answer.future,
        proxyNeedsAttention: () async => false,
      );
      await record(bitcoin, success: false);
      final pending = record(bitcoin, success: false);
      warnings.reset();
      answer.complete(false);
      await pending;
      expect(warnings.visible(syncing: {}), isEmpty);
    });

    test(
      'a later failure keeps the earlier answer until its own arrives',
      () async {
        final answers = <Completer<bool>>[];
        warnings = HomeNetworkWarnings(
          serverOnline: (_) {
            final answer = Completer<bool>();
            answers.add(answer);
            return answer.future;
          },
          proxyNeedsAttention: () async => false,
        );
        await record(bitcoin, success: false);
        final second = record(bitcoin, success: false);
        answers.single.complete(true);
        await second;
        expect(warnings.walletNotUpdated(syncing: {}), isTrue);
        final third = record(bitcoin, success: false);
        expect(warnings.walletNotUpdated(syncing: {}), isTrue);
        answers.last.complete(false);
        await third;
        expect(warnings.walletNotUpdated(syncing: {}), isFalse);
        expect(warnings.visible(syncing: {}), hasLength(1));
      },
    );

    test('a wallet that is no longer a default is forgotten', () async {
      await record(bitcoin, success: false);
      await record(bitcoin, success: false);
      warnings.retain({liquid});
      expect(warnings.visible(syncing: {}), isEmpty);
    });
  });

  group('HomeSwapServerWarning', () {
    final start = DateTime.utc(2026, 12, 30, 12);
    SwapServerConnectionEvent at(SwapServerConnection kind, int seconds) =>
        SwapServerConnectionEvent(kind, start.add(Duration(seconds: seconds)));
    DateTime time(int seconds) => start.add(Duration(seconds: seconds));

    test('warns after two failed connection attempts in a row', () {
      final warning = HomeSwapServerWarning();
      expect(
        warning.record(at(SwapServerConnection.connectFailed, 0)),
        isFalse,
      );
      expect(warning.visible(swapsInProgress: true, now: time(0)), isFalse);
      expect(warning.record(at(SwapServerConnection.connectFailed, 2)), isTrue);
      expect(warning.visible(swapsInProgress: true, now: time(2)), isTrue);
    });

    test('never warns without a swap in progress', () {
      final warning = HomeSwapServerWarning()
        ..record(at(SwapServerConnection.connectFailed, 0))
        ..record(at(SwapServerConnection.connectFailed, 2));
      expect(warning.visible(swapsInProgress: false, now: time(2)), isFalse);
    });

    test('a connection that drops at once counts as a failure', () {
      final warning = HomeSwapServerWarning()
        ..record(at(SwapServerConnection.connected, 0))
        ..record(at(SwapServerConnection.closed, 1))
        ..record(at(SwapServerConnection.connected, 3));
      expect(warning.visible(swapsInProgress: true, now: time(3)), isFalse);
      warning.record(at(SwapServerConnection.closed, 4));
      expect(warning.visible(swapsInProgress: true, now: time(4)), isTrue);
    });

    test('a connection clears the warning only once it has held', () {
      final warning = HomeSwapServerWarning()
        ..record(at(SwapServerConnection.connectFailed, 0))
        ..record(at(SwapServerConnection.connectFailed, 2))
        ..record(at(SwapServerConnection.connected, 4));
      expect(warning.visible(swapsInProgress: true, now: time(5)), isTrue);
      expect(warning.clearsAt, time(4).add(HomeSwapServerWarning.heldAfter));
      expect(warning.visible(swapsInProgress: true, now: time(14)), isFalse);
      warning.record(at(SwapServerConnection.closed, 300));
      expect(warning.visible(swapsInProgress: true, now: time(300)), isFalse);
      warning.record(at(SwapServerConnection.connectFailed, 301));
      expect(warning.visible(swapsInProgress: true, now: time(301)), isFalse);
    });

    test('a restart clears the count', () {
      final warning = HomeSwapServerWarning()
        ..record(at(SwapServerConnection.connectFailed, 0))
        ..record(at(SwapServerConnection.connectFailed, 2));
      expect(warning.record(at(SwapServerConnection.restarted, 3)), isTrue);
      warning.record(at(SwapServerConnection.connectFailed, 4));
      expect(warning.visible(swapsInProgress: true, now: time(4)), isFalse);
    });

    test('a replayed streak from a listener that joined late still warns', () {
      final warning = HomeSwapServerWarning()
        ..record(at(SwapServerConnection.connectFailed, 0))
        ..record(at(SwapServerConnection.connectFailed, 60));
      expect(warning.visible(swapsInProgress: true, now: time(90)), isTrue);
    });
  });

  test('the threshold is two resolved failures', () {
    expect(homeWarningFailureThreshold, 2);
  });
}
