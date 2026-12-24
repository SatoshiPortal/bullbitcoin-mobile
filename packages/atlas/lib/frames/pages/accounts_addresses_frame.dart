import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/accounts_wallet_details_frame.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart'
    show copyReceiveFixture;
import 'package:atlas/frames/wallet_demo.dart';
import 'package:address_view_pages/address_view_pages.dart'
    show
        AddressViewLocalizations,
        AddressDetailBalance,
        AddressDetailCard,
        AddressesPage,
        AddressesTab,
        ReceiveAddressDetailDialog,
        ReceiveAddressText;
import 'package:bull_ui/bull_ui.dart' show BullThemeX, BullTypographyX;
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
            address: ReceiveAddressText(
              address.value,
              style: context.bullType.subtitle.copyWith(
                fontWeight: FontWeight.w500,
              ),
              color: context.bull.primary,
              onOpen: () => _openAddress(context, address.value),
              onCopy: () => copyReceiveFixture(context, address.value),
            ),
            balance: AddressDetailBalance(balanceSat: address.sats),
          );
        },
      );
    },
  );

  Future<void> _openAddress(BuildContext context, String address) =>
      ReceiveAddressDetailDialog.show(
        context,
        builder: (dialogContext) => ReceiveAddressDetailDialog(
          data: address,
          clipboardText: address,
          copy: ReceiveAddressDetailDialog.localizedCopy(context),
          getExplorerUrl: () async =>
              'https://explorer.example.invalid/address/$address',
          onCopy: (value) {
            Navigator.of(dialogContext).pop();
            copyReceiveFixture(context, value);
          },
          onCopyLink: (value) {
            Navigator.of(dialogContext).pop();
            copyReceiveFixture(context, value);
          },
          onOpenLink: (_) => Navigator.of(dialogContext).pop(),
        ),
      );
}
