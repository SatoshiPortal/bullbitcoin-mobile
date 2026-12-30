import 'package:sync/sync.dart' show WalletKey;

import 'home_warning_threshold.dart';

/// Which electrum servers are failing to sync.
///
/// The bloc used to build an English sentence here ("Bitcoin & Liquid electrum
/// server failure") and the UI rendered it verbatim, so the warning was
/// untranslated in every locale. The reason is a type now; the wording belongs
/// to the presentation layer (#1895).
enum ElectrumServerDown { bitcoin, liquid, both }

class WalletWarning {
  final ElectrumServerDown reason;
  final WalletWarningAction action;
  final WarningType type;

  const WalletWarning({
    required this.reason,
    required this.action,
    required this.type,
  });
}

enum WarningType { info, error }

enum WalletWarningAction { electrumSettings, torSettings }

typedef _WalletStreak = ({
  bool isLiquid,
  int failures,
  bool? serverOnline,
  int outcome,
});

/// Home's sync warnings, decided from the default wallets alone.
///
/// A wallet needs [homeWarningFailureThreshold] failed syncs in a row before
/// anything shows, a success clears it, and nothing shows for a wallet while
/// it is syncing. Each failure past the threshold checks the wallet's server:
/// an offline server raises the server card, an online one only the
/// wallet-not-updated card, never both. The proxy diagnostic runs only for an
/// offline Bitcoin server.
final class HomeNetworkWarnings {
  final Future<bool> Function(WalletKey key) _serverOnline;
  final Future<bool> Function() _proxyNeedsAttention;
  final Map<WalletKey, _WalletStreak> _wallets = {};
  bool _proxyAttention = false;
  bool _closed = false;
  int _epoch = 0;

  HomeNetworkWarnings({
    required this._serverOnline,
    required this._proxyNeedsAttention,
  });

  /// Records one resolved sync of a default wallet at once. The server check
  /// it may wait for is dropped when a newer outcome of the wallet, a newer
  /// run ([isCurrent] false) or a new catalogue epoch arrives first. False
  /// once closed.
  Future<bool> update({
    required WalletKey key,
    required bool isLiquid,
    required bool success,
    required bool Function() isCurrent,
  }) async {
    if (_closed) return false;
    final previous = _wallets[key];
    final outcome = (previous?.outcome ?? 0) + 1;
    if (success) {
      _wallets[key] = (
        isLiquid: isLiquid,
        failures: 0,
        serverOnline: null,
        outcome: outcome,
      );
      return true;
    }
    final failures = (previous?.failures ?? 0) + 1;
    _wallets[key] = (
      isLiquid: isLiquid,
      failures: failures,
      serverOnline: previous?.serverOnline,
      outcome: outcome,
    );
    if (failures < homeWarningFailureThreshold) return true;
    final epoch = _epoch;
    final online = await _serverOnline(key);
    final proxyAttention = !isLiquid && !online && await _proxyNeedsAttention();
    if (_closed) return false;
    final current = _wallets[key];
    if (epoch != _epoch ||
        current == null ||
        current.outcome != outcome ||
        !isCurrent()) {
      return true;
    }
    _wallets[key] = (
      isLiquid: isLiquid,
      failures: failures,
      serverOnline: online,
      outcome: outcome,
    );
    if (!isLiquid && !online) _proxyAttention = proxyAttention;
    return true;
  }

  /// The server card for checked wallets not syncing right now.
  List<WalletWarning> visible({required Set<WalletKey> syncing}) {
    final offline = _checked(syncing).where((wallet) => !wallet.online);
    final bitcoinDown = offline.any((wallet) => !wallet.isLiquid);
    final liquidDown = offline.any((wallet) => wallet.isLiquid);
    final reason = switch ((bitcoinDown, liquidDown)) {
      (true, true) => ElectrumServerDown.both,
      (true, false) => ElectrumServerDown.bitcoin,
      (false, true) => ElectrumServerDown.liquid,
      (false, false) => null,
    };
    if (reason == null) return const [];
    return [
      WalletWarning(
        reason: reason,
        action: bitcoinDown && _proxyAttention
            ? WalletWarningAction.torSettings
            : WalletWarningAction.electrumSettings,
        type: WarningType.error,
      ),
    ];
  }

  /// A checked wallet failed with its server online. Never alongside the
  /// server card.
  bool walletNotUpdated({required Set<WalletKey> syncing}) =>
      visible(syncing: syncing).isEmpty &&
      _checked(syncing).any((wallet) => wallet.online);

  Iterable<({bool isLiquid, bool online})> _checked(Set<WalletKey> syncing) =>
      _wallets.entries
          .where(
            (entry) =>
                entry.value.failures >= homeWarningFailureThreshold &&
                entry.value.serverOnline != null &&
                !syncing.contains(entry.key),
          )
          .map(
            (entry) => (
              isLiquid: entry.value.isLiquid,
              online: entry.value.serverOnline!,
            ),
          );

  /// Forgets wallets that are no longer defaults.
  void retain(Set<WalletKey> defaults) =>
      _wallets.removeWhere((key, _) => !defaults.contains(key));

  /// Starts a new catalogue epoch: both the published facts and any pending
  /// check belong to the retired inventory.
  void reset() {
    _epoch++;
    _wallets.clear();
    _proxyAttention = false;
  }

  void close() => _closed = true;
}
