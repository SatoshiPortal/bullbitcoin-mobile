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
    late HomeNetworkWarnings warnings;

    setUp(() {
      proxy = false;
      proxyReads = 0;
      warnings = HomeNetworkWarnings(() async {
        proxyReads++;
        return proxy;
      });
    });

    Future<void> record(WalletKey key, {required bool success}) =>
        warnings.update(
          key: key,
          isLiquid: key.network is LiquidNetwork,
          success: success,
          isCurrent: () => true,
        );

    test('one failed sync is not enough to warn', () async {
      await record(bitcoin, success: false);
      expect(warnings.visible(syncing: {}), isEmpty);
      expect(proxyReads, 0);
    });

    test('two failed syncs in a row warn, a success clears at once', () async {
      await record(bitcoin, success: false);
      await record(bitcoin, success: false);
      expect(
        warnings.visible(syncing: {}).single.reason,
        ElectrumServerDown.bitcoin,
      );

      await record(bitcoin, success: true);
      expect(warnings.visible(syncing: {}), isEmpty);
    });

    test('a success between failures restarts the count', () async {
      await record(bitcoin, success: false);
      await record(bitcoin, success: true);
      await record(bitcoin, success: false);
      expect(warnings.visible(syncing: {}), isEmpty);
    });

    test('nothing shows for a wallet while it syncs', () async {
      await record(bitcoin, success: false);
      await record(bitcoin, success: false);
      await record(liquid, success: false);
      await record(liquid, success: false);
      expect(
        warnings.visible(syncing: {bitcoin}).single.reason,
        ElectrumServerDown.liquid,
      );
      expect(warnings.visible(syncing: {bitcoin, liquid}), isEmpty);
      expect(
        warnings.visible(syncing: {}).single.reason,
        ElectrumServerDown.both,
      );
    });

    test('the proxy is checked only once Bitcoin is down', () async {
      proxy = true;
      await record(liquid, success: false);
      await record(liquid, success: false);
      expect(proxyReads, 0);
      expect(
        warnings.visible(syncing: {}).single.action,
        WalletWarningAction.electrumSettings,
      );

      await record(bitcoin, success: false);
      expect(proxyReads, 0);
      await record(bitcoin, success: false);
      expect(proxyReads, 1);
      expect(
        warnings.visible(syncing: {}).single.action,
        WalletWarningAction.torSettings,
      );
    });

    test('a wallet that is no longer a default is forgotten', () async {
      await record(bitcoin, success: false);
      await record(bitcoin, success: false);
      warnings.retain({liquid});
      expect(warnings.visible(syncing: {}), isEmpty);
    });

    test(
      'a retired proxy answer still keeps the failure it waited on',
      () async {
        final answer = Completer<bool>();
        warnings = HomeNetworkWarnings(() => answer.future);
        await record(bitcoin, success: false);
        var current = true;
        final pending = warnings.update(
          key: bitcoin,
          isLiquid: false,
          success: false,
          isCurrent: () => current,
        );
        current = false;
        answer.complete(true);
        expect(await pending, isTrue);
        final warning = warnings.visible(syncing: {}).single;
        expect(warning.reason, ElectrumServerDown.bitcoin);
        expect(warning.action, WalletWarningAction.electrumSettings);
      },
    );

    test(
      'retaining the defaults keeps an outcome waiting for the proxy',
      () async {
        final answer = Completer<bool>();
        warnings = HomeNetworkWarnings(() => answer.future);
        await record(bitcoin, success: false);
        final pending = warnings.update(
          key: bitcoin,
          isLiquid: false,
          success: false,
          isCurrent: () => true,
        );
        warnings.retain({bitcoin, liquid});
        answer.complete(true);
        expect(await pending, isTrue);
        expect(
          warnings.visible(syncing: {}).single.action,
          WalletWarningAction.torSettings,
        );
      },
    );

    test('a new catalogue epoch retires a pending proxy answer', () async {
      final answer = Completer<bool>();
      warnings = HomeNetworkWarnings(() => answer.future);
      await record(bitcoin, success: false);
      final pending = warnings.update(
        key: bitcoin,
        isLiquid: false,
        success: false,
        isCurrent: () => true,
      );
      warnings.reset();
      answer.complete(true);
      await pending;
      expect(warnings.visible(syncing: {}), isEmpty);
    });

    test('reset forgets every count', () async {
      await record(bitcoin, success: false);
      warnings.reset();
      await record(bitcoin, success: false);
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
