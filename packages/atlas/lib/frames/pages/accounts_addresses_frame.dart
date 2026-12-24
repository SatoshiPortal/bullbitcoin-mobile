import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/accounts_wallet_details_frame.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart'
    show copyReceiveFixture;
import 'package:atlas/frames/wallet_demo.dart';
import 'package:address_view_pages/address_view_pages.dart'
    show
        AddressChangeNotice,
        AddressDetailBalance,
        AddressDetailCard,
        AddressesPage,
        ReceiveAddressDetailDialog,
        ReceiveAddressText;
import 'package:bull_ui/bull_ui.dart' show BullThemeX, BullTypographyX;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class AccountsAddressesFrame extends StatefulWidget {
  const AccountsAddressesFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  State<AccountsAddressesFrame> createState() => _AccountsAddressesFrameState();
}

class _AccountsAddressesFrameState extends State<AccountsAddressesFrame> {
  final _scrollController = ScrollController();
  final _tab = ValueNotifier('Receive');

  @override
  void dispose() {
    _scrollController.dispose();
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    initialPathParameters: const {'walletId': accountsFixtureWalletId},
    builder: (_) => ValueListenableBuilder(
      valueListenable: _tab,
      builder: (context, tab, _) {
        final walletId = GoRouterState.of(context).pathParameters['walletId'];
        final liquid = walletId == demoLiquidWalletId;
        final addresses = demoAddresses(walletId, receive: tab == 'Receive');
        return AddressesPage(
          title: 'Addresses',
          receiveLabel: 'Receive',
          changeLabel: 'Change',
          selectedTab: tab,
          onTabSelected: (value) {
            if (liquid && value == 'Change') {
              AddressChangeNotice.show(
                context,
                child: const AddressChangeNotice(
                  title: 'Feature Coming Soon',
                  description: 'Display wallet Change addresses',
                  okLabel: 'OK',
                ),
              );
            }
            _tab.value = value;
          },
          emptyMessage: liquid && tab == 'Change'
              ? 'Change addresses coming soon'
              : 'No addresses found',
          loading: false,
          scrollController: _scrollController,
          itemCount: addresses.length,
          itemBuilder: (context, index) {
            final address = addresses[index];
            return AddressDetailCard(
              usageLabel: address.used ? 'Used' : 'Unused',
              indexLabel: 'Index: $index',
              balanceLabel: 'Balance: ',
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
    ),
  );

  Future<void> _openAddress(BuildContext context, String address) =>
      ReceiveAddressDetailDialog.show(
        context,
        builder: (dialogContext) => ReceiveAddressDetailDialog(
          data: address,
          clipboardText: address,
          copy: const (
            title: 'Address',
            addressTab: 'Address',
            paymentUriTab: 'Payment URI',
            copy: 'Tap to copy',
            copyLink: 'Copy link',
            viewInExplorer: 'View in explorer',
          ),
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
