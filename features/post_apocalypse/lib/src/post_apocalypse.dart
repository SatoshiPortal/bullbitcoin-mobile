import 'package:apocalypse/apocalypse.dart';
import 'package:fees/fees.dart';
import 'package:flutter/foundation.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart' show BuildContext;
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:swap_feature/swap_feature.dart'
    show TransferDestination, TransferSource;

import 'data/post_apocalypse_storage.dart';
import 'domain/post_apocalypse_failure.dart';
import 'post_apocalypse_electrum.dart';
import 'post_apocalypse_feature.dart' show PostApocalypseNavigation;
import 'post_apocalypse_stateful_signing.dart';

/// Rounds a [NetworkFee] preset to a clamped integer sat/vB rate.
BigInt? presetFeeRateSatPerVb(NetworkFee? fee) => switch (fee) {
  RelativeFee(:final satPerVbyte)
      when satPerVbyte.isFinite && satPerVbyte > 0 =>
    BigInt.from(satPerVbyte.ceil().clamp(1, 1000000)),
  _ => null,
};

/// Public Post-Apocalypse facade registered in the app service locator.
abstract interface class PostApocalypse {
  ValueListenable<bool> get activated;

  /// Last known balance in satoshis, or null while inactive or unknown.
  ValueListenable<int?> get balanceSat;
  void rememberBalance(int? balanceSat);
  Future<Result<void, PostApocalypseFailure>> activate();
  Future<Result<HashcoverWallet, PostApocalypseFailure>> wallet();

  /// Opens the wallet and syncs it with the app's regtest Electrum server.
  Future<Result<HashcoverWallet, PostApocalypseFailure>> syncedWallet();
  bool handedOut(String address);

  /// Stored fingerprint for the active network when the feature applies, else null.
  Future<Fingerprint?> activatedFingerprint();

  /// Whether another phone was seen signing ahead of this wallet's counter.
  Future<bool> anotherPhoneSigned();
}

/// Default [PostApocalypse] capability backed by `packages/secrets`.
final class PostApocalypseCapability implements PostApocalypse {
  final ActiveEnvironmentReader _env;
  final WalletInventory _inv;
  final HashcoverWalletRepository _wallets;
  final PostApocalypsePreferencesRepository _prefs;
  final PostApocalypseElectrum _electrum;
  final Apocalypse? _apocalypse;
  final Fees? _fees;
  final PostApocalypseStatefulSigning Function()? _statefulSigning;
  final ValueNotifier<bool> _activated = ValueNotifier<bool>(false);
  final ValueNotifier<int?> _balanceSat = ValueNotifier<int?>(null);
  final Set<String> _handedOut = <String>{};
  BitcoinNetwork? _balanceNetwork;
  Future<Result<HashcoverWallet, PostApocalypseFailure>>? _syncInFlight;

  PostApocalypseCapability({
    required this._env,
    required this._inv,
    required this._wallets,
    required this._prefs,
    required this._electrum,
    this._apocalypse,
    this._fees,
    this._statefulSigning,
  });

  @override
  ValueListenable<bool> get activated => _activated;

  @override
  ValueListenable<int?> get balanceSat => _balanceSat;

  @override
  void rememberBalance(int? balanceSat) =>
      _balanceSat.value = _activated.value ? balanceSat : null;

  static (BitcoinNetwork, HashcoverNetwork)? _networksFor(BitcoinNetwork btc) =>
      switch (hashcoverNetworkFor(btc)) {
        final hc? => (btc, hc),
        null => null,
      };

  Future<Result<(BitcoinNetwork, HashcoverNetwork), PostApocalypseFailure>>
  _gate() async => switch (await _env.readActiveEnvironment()) {
    Err() => const Err(PostApocalypsePreferencesFailure()),
    Ok(:final value) => switch (_networksFor(value.bitcoinNetwork)) {
      final pair? => Ok(pair),
      null => const Err(PostApocalypseUnsupportedNetwork()),
    },
  };

  Future<bool> refresh() async {
    final btc = switch (await _gate()) {
      Ok(value: (final net, _)) => switch (await _prefs.readFingerprint(net)) {
        Ok(:final value) when value != null => net,
        _ => null,
      },
      Err() => null,
    };
    if (btc == null) {
      _balanceNetwork = null;
      _activated.value = false;
      _balanceSat.value = null;
      return false;
    }
    if (_balanceNetwork != btc) {
      _balanceNetwork = btc;
      _balanceSat.value = null;
    }
    return _activated.value = true;
  }

  Future<Result<HashcoverWallet, PostApocalypseFailure>> _open(
    BitcoinNetwork btc,
    HashcoverNetwork hc,
    Fingerprint fp,
  ) => _wallets.open(btc, hc, fp);

  @override
  Future<Result<void, PostApocalypseFailure>> activate() async {
    final gate = await _gate();
    if (gate case Err(:final failure)) return Err(failure);
    final (
      btc,
      hc,
    ) = (gate as Ok<(BitcoinNetwork, HashcoverNetwork), PostApocalypseFailure>)
        .value;
    final sel = await _inv.walletsForNetwork(btc);
    if (sel case Err(:final failure)) {
      return Err(PostApocalypseSecretFailure(failure));
    }
    final s = (sel as Ok<WalletSelection, SecretFailure>).value;
    final w = s.defaultWallet;
    final fp = w == null || !s.isComplete
        ? null
        : (w.secretFingerprint ?? w.masterFingerprint);
    if (fp == null) return const Err(PostApocalypseNoDefaultWallet());
    if (await _open(btc, hc, fp) case Err(:final failure)) return Err(failure);
    final saved = await _prefs.saveFingerprint(btc, fp);
    if (saved is Ok<void, PostApocalypseFailure>) {
      _balanceNetwork = btc;
      _balanceSat.value = null;
      _activated.value = true;
    }
    return saved;
  }

  Future<Result<(BitcoinNetwork, HashcoverWallet), PostApocalypseFailure>>
  _openActiveWallet() async {
    final gate = await _gate();
    if (gate case Err(:final failure)) return Err(failure);
    final (
      btc,
      hc,
    ) = (gate as Ok<(BitcoinNetwork, HashcoverNetwork), PostApocalypseFailure>)
        .value;
    switch (await _prefs.readFingerprint(btc)) {
      case Err(:final failure):
        return Err(failure);
      case Ok(value: null):
        return const Err(PostApocalypseNoDefaultWallet());
      case Ok(value: final fp?):
        switch (await _open(btc, hc, fp)) {
          case Err(:final failure):
            return Err(failure);
          case Ok(:final value):
            return Ok((btc, value));
        }
    }
  }

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> wallet() async =>
      switch (await _openActiveWallet()) {
        Err(:final failure) => Err(failure),
        Ok(value: (_, final opened)) => Ok(opened),
      };

  @override
  Future<bool> anotherPhoneSigned() async {
    switch (await _openActiveWallet()) {
      case Err():
        return false;
      case Ok(value: (final btc, final opened)):
        try {
          final key = await opened.shrincsPublicKeyHex();
          return await _prefs.readOtherPhoneSigned(btc, key);
        } on Exception {
          return false;
        }
    }
  }

  @override
  Future<Result<HashcoverWallet, PostApocalypseFailure>> syncedWallet() {
    final inFlight = _syncInFlight;
    if (inFlight != null) return inFlight;
    final future = _performSync();
    return _syncInFlight = future;
  }

  Future<Result<HashcoverWallet, PostApocalypseFailure>> _performSync() async {
    try {
      final openResult = await _openActiveWallet();
      final BitcoinNetwork btc;
      final HashcoverWallet opened;
      switch (openResult) {
        case Err(:final failure):
          return Err(failure);
        case Ok(value: (final net, final w)):
          btc = net;
          opened = w;
      }
      try {
        final syncResult = await _electrum.run<void>(
          network: btc,
          operation: (connection) => opened.sync_(connection: connection),
        );
        if (syncResult case Err(:final failure)) return Err(failure);
      } on HashcoverError {
        return const Err(PostApocalypseSyncFailure());
      } on Exception {
        return const Err(PostApocalypseSyncFailure());
      }
      // A wallet that has never received anything has never signed, so this phone may start its counter. Any other unknown key signs statelessly.
      try {
        if (await opened.counterState() is CounterState_Unknown &&
            (await opened.transactions()).isEmpty) {
          await opened.resumeCounter(next: BigInt.zero);
        }
      } on Exception {
        // Leave unknown so the next successful sync can try again.
      }
      return Ok(opened);
    } finally {
      _syncInFlight = null;
    }
  }

  @override
  bool handedOut(String address) => _handedOut.contains(address);

  /// Transfer destination targeting the active Post-Apocalypse wallet.
  TransferDestination destination(BitcoinNetwork network) =>
      _PostApocalypseDestination(this, network);

  TransferSource source(BitcoinNetwork network) =>
      _PostApocalypseSource(this, network);

  void _recordHandedOut(String address) => _handedOut.add(address);

  @override
  Future<Fingerprint?> activatedFingerprint() async => switch (await _gate()) {
    Ok(value: (final btc, _)) => switch (await _prefs.readFingerprint(btc)) {
      Ok(:final value) => value,
      Err() => null,
    },
    Err() => null,
  };

  @internal
  void dispose() {
    _wallets.dispose();
    _activated.dispose();
    _balanceSat.dispose();
  }
}

abstract class _PostApocalypseTransferPeer {
  final PostApocalypseCapability _pa;
  final BitcoinNetwork network;

  const _PostApocalypseTransferPeer(this._pa, this.network);

  String get id => 'post_apocalypse';

  String get label => 'Post-Apocalypse wallet';

  Future<BigInt?> balanceSat() async {
    switch (await _pa.syncedWallet()) {
      case Err():
        return null;
      case Ok(:final value):
        try {
          final balance = await value.balance();
          return balance.confirmedSat + balance.pendingSat;
        } on HashcoverError catch (_) {
          return null;
        } on Exception catch (_) {
          return null;
        }
    }
  }

  Future<String?> nextReceiveAddress() async {
    switch (await _pa.wallet()) {
      case Err():
        return null;
      case Ok(:final value):
        try {
          final address = await value.nextAddress();
          if (address.isEmpty) return null;
          _pa._recordHandedOut(address);
          return address;
        } on HashcoverError catch (_) {
          return null;
        } on Exception catch (_) {
          return null;
        }
    }
  }

  Future<void> synchronize() async {
    await _pa.syncedWallet();
  }
}

final class _PostApocalypseDestination extends _PostApocalypseTransferPeer
    implements TransferDestination {
  const _PostApocalypseDestination(super.pa, super.network);
}

final class _PostApocalypseSource extends _PostApocalypseTransferPeer
    implements TransferSource {
  const _PostApocalypseSource(super.pa, super.network);

  @override
  Future<bool> canPay({required BigInt amountSat}) async {
    final wallet = switch (await _pa.syncedWallet()) {
      Ok(:final value) => value,
      Err() => null,
    };
    if (wallet == null) return true;
    try {
      final address = await wallet.nextAddress();
      if (address.isEmpty) return true;
      final active = await _pa._apocalypse?.sendingOffNow() ?? false;
      final options = switch (await _pa._fees?.estimate(network)) {
        Ok(:final value) => value,
        _ => null,
      };
      final rate = presetFeeRateSatPerVb(options?.fastest) ?? BigInt.from(2);
      final signing = active ? _pa._statefulSigning?.call() : null;
      if (signing == null) {
        await wallet.prepareSend(
          address: address,
          amountSat: amountSat,
          feeRateSatPerVb: rate,
          path: active ? SpendPath.stateless : SpendPath.ecc,
        );
        return true;
      }
      return switch (await signing.prepare(
        network: network,
        wallet: wallet,
        address: address,
        amountSat: amountSat,
        feeRateSatPerVb: rate,
      )) {
        Ok() => true,
        Err(:final failure) =>
          failure.cause is! HashcoverError_InsufficientFunds,
      };
    } on HashcoverError_InsufficientFunds {
      return false;
    } on Exception {
      return true;
    }
  }

  @override
  Future<String?> refundAddress() => nextReceiveAddress();

  @override
  Future<String?> pay(
    BuildContext context, {
    required String address,
    required BigInt amountSat,
  }) => PostApocalypseNavigation.pay(
    context,
    address: address,
    amountSat: amountSat,
  );
}
