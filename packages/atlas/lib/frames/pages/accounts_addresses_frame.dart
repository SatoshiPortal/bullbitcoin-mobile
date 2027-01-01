import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/accounts_wallet_details_frame.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/viewer/atlas_identifier_sheet.dart';
import 'package:address_view_pages/address_view_pages.dart'
    show
        AddressViewLocalizations,
        AddressDetailBalance,
        AddressDetailCard,
        AddressesPage,
        AddressesTab;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class AccountsAddressesFrame extends StatelessWidget {
  const AccountsAddressesFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': accountsFixtureWalletId},
    builder: (context) {
      final copy = AddressViewLocalizations.of(context);
      final walletId = GoRouterState.of(context).pathParameters['walletId'];
      final liquid = walletId == demoLiquidWalletId;
      final tab = AtlasFixtureVariants.of(context, entry.id) == 'change'
          ? AddressesTab.change
          : AddressesTab.receive;
      final addresses = demoAddresses(
        walletId,
        receive: tab == AddressesTab.receive,
      );
      return AddressesPage(
        isLiquid: liquid,
        selectedTab: tab,
        onTabSelected: (value) =>
            AtlasFixtureVariants.select(context, entry.id, value.name),
        loading: false,
        itemCount: addresses.length,
        itemBuilder: (context, index) {
          final address = addresses[index];
          return AddressDetailCard(
            usageLabel: address.used
                ? copy.addressCardUsedLabel
                : copy.addressCardUnusedLabel,
            indexLabel: AddressDetailCard.localizedIndex(context, index),
            balanceLabel: copy.addressCardBalanceLabel,
            address: address.value,
            loadAddressActions: () async => atlasIdentifierActions(context),
            balance: AddressDetailBalance(balanceSat: address.sats),
          );
        },
      );
    },
  );
}
