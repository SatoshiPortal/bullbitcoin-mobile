import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/pages.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

const accountsFixtureWalletId = 'atlas-savings';

class AccountsWalletDetailsFrame extends StatelessWidget {
  const AccountsWalletDetailsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': accountsFixtureWalletId},
    builder: (context) {
      final walletId = GoRouterState.of(context).pathParameters['walletId'];
      final wallet = demoWallets
          .where((wallet) => wallet.id == walletId)
          .firstOrNull;
      final liquid = wallet?.liquid ?? false;
      final deletable =
          walletId == accountsFixtureWalletId || wallet?.watchOnly == true;
      return WalletDetailsPage(
        title: wallet?.title ?? 'Savings',
        deleteLabel: 'Delete Wallet',
        deletingMessage: 'Deleting wallet…',
        addressesLabel: 'Addresses',
        copyLabel: 'Copy',
        copiedMessage: 'Copied to clipboard',
        fields: [
          (label: 'Wallet fingerprint', value: 'b011b011', copyable: false),
          (label: 'Pubkey', value: 'DEMO_PUBLIC_KEY_NOT_VALID', copyable: true),
          (
            label: 'Descriptor',
            value: 'DEMO_DESCRIPTOR_NOT_VALID',
            copyable: true,
          ),
          (
            label: 'Address type',
            value: liquid ? 'Confidential Segwit' : 'Native Segwit',
            copyable: false,
          ),
          (
            label: 'Network',
            value: liquid ? 'Liquid Network' : 'Bitcoin Network',
            copyable: false,
          ),
          (
            label: 'Derivation Path',
            value: liquid ? "m/84'/1776'/0'" : "m/84'/0'/0'",
            copyable: false,
          ),
          (
            label: 'Signer',
            value: wallet?.watchOnly == true ? 'None' : 'Local',
            copyable: false,
          ),
          (label: 'Signer Device', value: 'Not supported', copyable: false),
        ],
        showDelete: deletable,
        onDelete: () => WalletDeletionSheet.show(
          context,
          builder: (_) => WalletDeletionSheet(
            title: 'Delete Wallet',
            message: 'Are you sure you want to delete this wallet?',
            deleteLabel: 'Delete',
            cancelLabel: 'Cancel',
            onConfirm: () {},
          ),
        ),
        discovery: WalletDiscoveryControl(
          label: 'Scan for missing transactions',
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
