import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:meta/meta.dart';

/// An app wallet a sell or pay order can be paid from: one this device signs for.
@immutable
final class AppWallet {
  final String walletId;
  final BtcNetwork rail;
  final String? label;

  /// One of the app's wallets created at setup.
  final bool isDefault;

  const AppWallet({
    required this.walletId,
    required this.rail,
    this.label,
    this.isDefault = false,
  });

  PayinFromAppWallet get source =>
      PayinFromAppWallet(walletId, rail, label: label, isDefault: isDefault);

  @override
  bool operator ==(Object other) =>
      other is AppWallet &&
      other.walletId == walletId &&
      other.rail == rail &&
      other.label == label &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(walletId, rail, label, isDefault);
}

/// The wallets an order can be paid from.
extension AppWallets on List<AppWallet> {
  AppWallet? of(PayinSource? source) {
    if (source case PayinFromAppWallet(:final walletId, :final rail)) {
      for (final wallet in this) {
        if (wallet.walletId == walletId && wallet.rail == rail) return wallet;
      }
    }
    return null;
  }

  /// The source picked when the flow opens: the one Liquid wallet created
  /// at setup, else the first wallet; none when several Liquid setup
  /// wallets conflict, or there is no wallet.
  PayinSource? get initialSource {
    final liquidDefaults = [
      for (final wallet in this)
        if (wallet.isDefault && wallet.rail == BtcNetwork.liquid) wallet,
    ];
    return switch (liquidDefaults) {
      [final wallet] => wallet.source,
      [] => isEmpty ? null : first.source,
      [_, _, ...] => null,
    };
  }
}

/// Whether [source] can pay in: an app wallet on a rail the app can spend
/// from, or any rail that can be paid from outside.
bool payinSourceAllowed(PayinSource source) => switch (source) {
  PayinFromAppWallet(:final rail) => rail.rail.canBeAppWallet,
  PayinFromExternal(:final rail) => rail.rail.canBeExternalPayin,
};
