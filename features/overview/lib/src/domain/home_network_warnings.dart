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

/// Home's sync warnings, decided from the default wallets alone.
///
/// A warning counts only resolved syncs: a wallet needs
/// [homeWarningFailureThreshold] failed syncs in a row before it raises one,
/// a success clears it, and nothing shows for a wallet while it is syncing.
/// The proxy diagnostic runs only for a Bitcoin failure; a Liquid failure
/// alone never needs a proxy check.
final class HomeNetworkWarnings {
  final Future<bool> Function() _proxyNeedsAttention;
  final Map<WalletKey, ({bool isLiquid, int failures})> _wallets = {};
  bool _proxyAttention = false;
  bool _closed = false;
  int _proxyVersion = 0;

  HomeNetworkWarnings(this._proxyNeedsAttention);

  /// Records one resolved sync of a default wallet at once; only the proxy
  /// answer it may wait for can be retired, by a newer run of the wallet or a
  /// new catalogue epoch. False once closed.
  Future<bool> update({
    required WalletKey key,
    required bool isLiquid,
    required bool success,
    required bool Function() isCurrent,
  }) async {
    if (_closed) return false;
    final failures = success ? 0 : (_wallets[key]?.failures ?? 0) + 1;
    _wallets[key] = (isLiquid: isLiquid, failures: failures);
    if (isLiquid || failures < homeWarningFailureThreshold) return true;
    final proxyVersion = ++_proxyVersion;
    final proxyAttention = await _proxyNeedsAttention();
    if (_closed) return false;
    if (proxyVersion == _proxyVersion && isCurrent()) {
      _proxyAttention = proxyAttention;
    }
    return true;
  }

  /// The Electrum card for the wallets not syncing right now.
  List<WalletWarning> visible({required Set<WalletKey> syncing}) {
    final down = _down(syncing);
    final bitcoinDown = down.any((wallet) => !wallet.isLiquid);
    final liquidDown = down.any((wallet) => wallet.isLiquid);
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

  Iterable<({bool isLiquid, int failures})> _down(Set<WalletKey> syncing) =>
      _wallets.entries
          .where(
            (entry) =>
                entry.value.failures >= homeWarningFailureThreshold &&
                !syncing.contains(entry.key),
          )
          .map((entry) => entry.value);

  /// Forgets wallets that are no longer defaults. Outcomes of the remaining
  /// defaults, settled or still waiting for the proxy, stay.
  void retain(Set<WalletKey> defaults) =>
      _wallets.removeWhere((key, _) => !defaults.contains(key));

  /// Starts a new catalogue epoch: both the published facts and any pending
  /// proxy diagnostic belong to the retired inventory.
  void reset() {
    _proxyVersion++;
    _wallets.clear();
    _proxyAttention = false;
  }

  void close() => _closed = true;
}
