import 'package:flutter_test/flutter_test.dart';
import 'package:overview/overview.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart' show SwapServerConnection;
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

    test('a retired outcome changes nothing', () async {
      await record(bitcoin, success: false);
      final applied = await warnings.update(
        key: bitcoin,
        isLiquid: false,
        success: false,
        isCurrent: () => false,
      );
      expect(applied, isFalse);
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
    test('warns after two failed connection attempts in a row', () {
      final warning = HomeSwapServerWarning();
      expect(warning.record(SwapServerConnection.connectFailed), isFalse);
      expect(warning.visible(swapsInProgress: true), isFalse);
      expect(warning.record(SwapServerConnection.connectFailed), isTrue);
      expect(warning.visible(swapsInProgress: true), isTrue);
    });

    test('never warns without a swap in progress', () {
      final warning = HomeSwapServerWarning()
        ..record(SwapServerConnection.connectFailed)
        ..record(SwapServerConnection.connectFailed);
      expect(warning.visible(swapsInProgress: false), isFalse);
    });

    test('a connection or a restart clears the count', () {
      for (final clear in [
        SwapServerConnection.connected,
        SwapServerConnection.restarted,
      ]) {
        final warning = HomeSwapServerWarning()
          ..record(SwapServerConnection.connectFailed)
          ..record(SwapServerConnection.connectFailed);
        expect(warning.record(clear), isTrue);
        expect(warning.visible(swapsInProgress: true), isFalse);
        warning.record(SwapServerConnection.connectFailed);
        expect(warning.visible(swapsInProgress: true), isFalse);
      }
    });
  });

  test('the threshold is two resolved failures', () {
    expect(homeWarningFailureThreshold, 2);
  });
}
