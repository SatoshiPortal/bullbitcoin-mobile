import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/accounts_wallet_details_frame.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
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
  // Public, synthetic witness programs. No funded or user-owned addresses.
  static const _receive = [
    'bc1qqyqszqgpqyqszqgpqyqszqgpqyqszqgpyfl4f3',
    'bc1qqgpqyqszqgpqyqszqgpqyqszqgpqyqsz4desz8',
    'bc1qqvpsxqcrqvpsxqcrqvpsxqcrqvpsxqcr5ac3gx',
    'bc1qqszqgpqyqszqgpqyqszqgpqyqszqgpqy5dl506',
    'bc1qq5zs2pg9q5zs2pg9q5zs2pg9q5zs2pg94a749m',
  ];
  static const _change = [
    'bc1qqcrqvpsxqcrqvpsxqcrqvpsxqcrqvpsxyecswd',
    'bc1qqurswpc8qurswpc8qurswpc8qurswpc89fe3yv',
  ];
  static const _liquidReceive = [
    'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2q',
  ];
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
        final liquid = walletId == 'atlas-lbtc';
        final addresses = switch ((liquid, tab)) {
          (true, 'Receive') => _liquidReceive,
          (true, _) => const <String>[],
          (false, 'Receive') => _receive,
          (false, _) => _change,
        };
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
            final used = index == 0;
            final address = addresses[index];
            return AddressDetailCard(
              usageLabel: used ? 'Used' : 'Unused',
              indexLabel: 'Index: $index',
              balanceLabel: 'Balance: ',
              address: ReceiveAddressText(
                address,
                style: context.bullType.subtitle.copyWith(
                  fontWeight: FontWeight.w500,
                ),
                color: context.bull.primary,
                onOpen: () => _openAddress(context, address),
                onCopy: () {},
              ),
              balance: AddressDetailBalance(balanceSat: used ? 125000 : 0),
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
          onCopy: (_) => Navigator.of(dialogContext).pop(),
          onCopyLink: (_) => Navigator.of(dialogContext).pop(),
          onOpenLink: (_) => Navigator.of(dialogContext).pop(),
        ),
      );
}
