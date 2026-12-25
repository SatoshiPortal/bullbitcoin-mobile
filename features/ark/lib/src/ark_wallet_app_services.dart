import 'package:address_view/address_view.dart' show AddressView;
import 'package:bull_ui/bull_ui.dart' show BuildContext, Widget;
import 'package:fees/fees.dart' show Fees;
import 'package:get_it/get_it.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart'
    show WalletInventory, WalletRegistration, WalletRegistrationNotFoundFailure;
import 'package:spend/spend.dart' show Spend;
import 'package:sync/setup.dart'
    show ForegroundWalletSynchronization, WalletCatalogPort;
import 'package:sync/sync.dart' show SyncReason, WalletKey;

import 'ark_app_services.dart';
import 'data/ark_reserve_top_up.dart';
import 'domain/ark_display_data_port.dart';
import 'domain/ark_failure.dart';

/// Binds Ark to the app's wallet capabilities. Service lookups happen only
/// when a callback needs them. The host supplies the confirmation icon and navigation.
ArkAppServices arkWalletAppServices(
  GetIt locator, {
  Future<Result<void, ArkFailure>> Function(
    String walletId, {
    String? address,
    String? transactionId,
  })?
  labelExpiryPayout,
  Future<Result<void, ArkFailure>> Function(
    String walletId, {
    String? address,
    String? transactionId,
  })?
  labelAutoswap,
  Widget? confirmIcon,
  void Function(BuildContext context)? onHome,
}) => ArkAppServices(
  nextReceiveAddress: (walletId) async => switch (await locator<AddressView>()
      .receiveAddress(walletId: walletId, advance: true)) {
    Ok(:final value) => Ok(value.address),
    Err() => const Err(ArkServiceUnavailableFailure()),
  },
  send: (walletId, address, amount) => arkReserveSend(
    network: BitcoinNetwork.regtest,
    spend: locator<Spend>(),
    fees: locator<Fees>(),
    synchronize: (id) async {
      // This is a best-effort refresh, not Spend authorization.
      if (await locator<WalletInventory>().readWallet(id) case Ok(
        :final value,
      )) {
        await locator<ForegroundWalletSynchronization>().executeKey(
          WalletKey(id: value.id, network: value.network),
          locator<WalletCatalogPort>(),
          reason: SyncReason.manual,
        );
      }
    },
  )(walletId, address, amount),
  labelExpiryPayout: labelExpiryPayout,
  labelAutoswap: labelAutoswap,
  bitcoinWallets: () async => switch (await locator<WalletInventory>()
      .walletsForNetwork(BitcoinNetwork.regtest)) {
    Err() => const Err(ArkFeatureStorageFailure()),
    Ok(:final value) => Ok([
      for (final wallet in value.wallets)
        (id: wallet.id, name: _walletName(wallet)),
    ]),
  },
  walletName: (walletId) async =>
      switch (await locator<WalletInventory>().readWallet(walletId)) {
        Ok(:final value) => switch (_walletName(value)) {
          final name? => ArkNamedSourceWallet(name),
          null => const ArkDefaultSourceWallet(),
        },
        Err(failure: WalletRegistrationNotFoundFailure()) => null,
        Err() => throw const _ArkWalletNameException(),
      },
  confirmIcon: confirmIcon,
  onHome: onHome,
);

/// Null for the Secure Bitcoin wallet.
String? _walletName(WalletRegistration wallet) => switch (wallet) {
  WalletRegistration(isDefault: true) => null,
  WalletRegistration(:final label?) when label.trim().isNotEmpty => label,
  _ => _sourceOrigin(wallet.id),
};

String _sourceOrigin(String id) {
  const suffix = ':regtest';
  return id.endsWith(suffix) ? id.substring(0, id.length - suffix.length) : id;
}

final class _ArkWalletNameException implements Exception {
  const _ArkWalletNameException();
}
