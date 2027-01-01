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

  /// Its unfrozen coins, in sats; null when they could not be read.
  final int? balanceSats;

  const AppWallet({
    required this.walletId,
    required this.rail,
    this.label,
    this.isDefault = false,
    this.balanceSats,
  });

  PayinFromAppWallet get source =>
      PayinFromAppWallet(walletId, rail, label: label, isDefault: isDefault);

  @override
  bool operator ==(Object other) =>
      other is AppWallet &&
      other.walletId == walletId &&
      other.rail == rail &&
      other.label == label &&
      other.isDefault == isDefault &&
      other.balanceSats == balanceSats;

  @override
  int get hashCode =>
      Object.hash(walletId, rail, label, isDefault, balanceSats);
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

  /// The source picked when the flow opens: the wallet [covering] any
  /// amount, else the one Liquid wallet created at setup, else the first
  /// wallet; none when several Liquid setup wallets conflict, or there is no
  /// wallet.
  PayinSource? get initialSource {
    final liquidDefaults = [
      for (final wallet in this)
        if (wallet.isDefault && wallet.rail == BtcNetwork.liquid) wallet,
    ];
    return switch (liquidDefaults) {
      [final wallet] => (covering(0) ?? wallet).source,
      [] => (covering(0) ?? firstOrNull)?.source,
      [_, _, ...] => null,
    };
  }

  /// The wallet that pays [sats] unless the user picks another: Liquid
  /// before Bitcoin, and on each the wallet created at setup first. Null
  /// when none is known to hold more than [sats].
  AppWallet? covering(int sats) {
    for (final rail in const [BtcNetwork.liquid, BtcNetwork.bitcoin]) {
      for (final isDefault in const [true, false]) {
        for (final wallet in this) {
          if (wallet.rail == rail &&
              wallet.isDefault == isDefault &&
              (wallet.balanceSats ?? 0) > sats) {
            return wallet;
          }
        }
      }
    }
    return null;
  }

  /// The source for the [amount] being entered, now [current]: the wallet
  /// [covering] it. [current] stays when the user [picked] it, while the
  /// amount can't be read, when no wallet covers it, and when the flow
  /// opened without a source.
  PayinSource? sourceFor(
    AmountEntryState amount, {
    required PayinSource? current,
    required bool picked,
  }) {
    if (picked || current == null || amount is! AmountEditing) return current;
    final sats = amount.draft.text.trim().isEmpty
        ? 0
        : amountDraftSats(amount.draft, amount.quote);
    return sats == null ? current : covering(sats)?.source ?? current;
  }
}

/// Whether [source] can pay in: an app wallet on a rail the app can spend
/// from, or any rail that can be paid from outside.
bool payinSourceAllowed(PayinSource source) => switch (source) {
  PayinFromAppWallet(:final rail) => rail.rail.canBeAppWallet,
  PayinFromExternal(:final rail) => rail.rail.canBeExternalPayin,
};
