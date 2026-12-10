import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';

const accountsFixtureWalletId = 'atlas-savings';

class AccountsWalletDetailsFrame extends StatelessWidget {
  const AccountsWalletDetailsFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': accountsFixtureWalletId},
    builder: (context) => WalletDetailsView(
      title: 'Savings',
      deleteLabel: 'Delete Wallet',
      deletingMessage: 'Deleting wallet…',
      addressesLabel: 'Addresses',
      copyLabel: 'Copy',
      copiedMessage: 'Copied to clipboard',
      fields: const [
        (label: 'Wallet fingerprint', value: 'b011b011', copyable: false),
        (label: 'Pubkey', value: 'DEMO_PUBLIC_KEY_NOT_VALID', copyable: true),
        (
          label: 'Descriptor',
          value: 'DEMO_DESCRIPTOR_NOT_VALID',
          copyable: true,
        ),
        (label: 'Address type', value: 'Native Segwit', copyable: false),
        (label: 'Network', value: 'Bitcoin Network', copyable: false),
        (label: 'Derivation Path', value: "m/84'/0'/0'", copyable: false),
        (label: 'Signer', value: 'Local', copyable: false),
        (label: 'Signer Device', value: 'Not supported', copyable: false),
      ],
      showDelete: true,
      onDelete: () {},
      discovery: BullButton.primary(
        label: 'Scan for missing transactions',
        onPressed: () {},
      ),
      onOpenAddresses: () {
        final walletId = GoRouterState.of(context).pathParameters['walletId'];
        if (walletId != null) {
          AtlasLink.open(
            context,
            'accounts-addresses',
            pathParameters: {'walletId': walletId},
          );
        }
      },
    ),
  );
}
