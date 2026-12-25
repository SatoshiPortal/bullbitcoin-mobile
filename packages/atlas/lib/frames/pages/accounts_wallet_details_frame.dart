import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:settings_pages/settings_pages.dart'
    show
        SettingsLocalizations,
        WalletDeletionSheet,
        WalletDetailsPage,
        WalletDiscoveryControl;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const accountsFixtureWalletId = demoSavingsWalletId;

/// Display-only Base58-shaped public keys with intentionally invalid checksums.
String _publicKey(String? id) {
  final prefix = switch (id) {
    demoBitcoinWalletId => 'xpub6Cm',
    demoLiquidWalletId => 'xpub6Zn',
    demoColdWalletId => 'xpub6Kp',
    _ => 'xpub6Dt',
  };
  return '${prefix}X7kZD3rWpQ8uMt4AdSjF5vhG2BceNUaxnr9TLaYKmj36sPKZ'
      'X7kZD3rWpQ8uMt4AdSjF5vhG2BceNUaxnr9TLaYKmj36sPKZX7kZD3rW';
}

class AccountsWalletDetailsFrame extends StatelessWidget {
  const AccountsWalletDetailsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': accountsFixtureWalletId},
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      final walletId = GoRouterState.of(context).pathParameters['walletId'];
      final wallet = demoWallets
          .where((wallet) => wallet.id == walletId)
          .firstOrNull;
      final liquid = wallet?.liquid ?? false;
      final xpub = _publicKey(walletId);
      final coinType = liquid ? 1776 : 0;
      final script = liquid ? 'elwpkh' : 'wpkh';
      final deletable =
          walletId == accountsFixtureWalletId || wallet?.watchOnly == true;
      return WalletDetailsPage(
        title: wallet?.title ?? copy.walletDetailsUnnamedWalletFallback,
        deleteLabel: copy.walletDeletionConfirmationTitle,
        deletingMessage: copy.walletDetailsDeletingMessage,
        addressesLabel: copy.addressViewAddressesTitle,
        copyLabel: copy.copyDialogButton,
        copiedMessage: copy.copiedToClipboard,
        fields: [
          (
            label: copy.walletDetailsWalletFingerprintLabel,
            value: 'b011b011',
            copyable: true,
          ),
          (label: copy.walletDetailsPubkeyLabel, value: xpub, copyable: true),
          (
            label: copy.walletDetailsDescriptorLabel,
            value: "$script([b011b011/84'/$coinType'/0']$xpub/0/*)",
            copyable: true,
          ),
          (
            label: copy.walletDetailsAddressTypeLabel,
            value: liquid ? 'Confidential Segwit' : 'Native Segwit',
            copyable: false,
          ),
          (
            label: copy.networkSelectorTitle,
            value: liquid ? 'Liquid Network' : 'Bitcoin Network',
            copyable: false,
          ),
          (
            label: copy.walletDetailsDerivationPathLabel,
            value: liquid ? "m/84'/1776'/0'" : "m/84'/0'/0'",
            copyable: false,
          ),
          (
            label: copy.walletDetailsSignerLabel,
            value: wallet?.watchOnly == true ? 'None' : 'Local',
            copyable: false,
          ),
          (
            label: copy.walletDetailsSignerDeviceLabel,
            value: copy.walletDetailsSignerDeviceNotSupported,
            copyable: false,
          ),
        ],
        showDelete: deletable,
        onDelete: () => WalletDeletionSheet.show(
          context,
          builder: (_) => WalletDeletionSheet(
            title: copy.walletDeletionConfirmationTitle,
            message: copy.walletDeletionConfirmationMessage,
            deleteLabel: copy.walletDeletionConfirmationDeleteButton,
            cancelLabel: copy.walletDeletionConfirmationCancelButton,
            onConfirm: () {},
          ),
        ),
        discovery: WalletDiscoveryControl(
          label: copy.walletDiscoveryButton,
          running: false,
          message: null,
          onScan: () {},
        ),
        onOpenAddresses: () {
          if (walletId != null) {
            AtlasLink.open(
              context,
              'accounts-addresses',
              pathParameters: {'walletId': walletId},
            );
          }
        },
      );
    },
  );
}
