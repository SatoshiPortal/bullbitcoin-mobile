import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/accounts_wallet_details_frame.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class AccountsAddressesFrame extends StatelessWidget {
  const AccountsAddressesFrame({required this.entry, super.key});

  final AtlasEntry entry;

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialPathParameters: const {'walletId': accountsFixtureWalletId},
    builder: (_) => const _AddressesFixture(),
  );
}

class _AddressesFixture extends StatefulWidget {
  const _AddressesFixture();

  @override
  State<_AddressesFixture> createState() => _AddressesFixtureState();
}

class _AddressesFixtureState extends State<_AddressesFixture> {
  final _scrollController = ScrollController();
  String _tab = 'Receive';

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AddressesPage(
    title: 'Addresses',
    receiveLabel: 'Receive',
    changeLabel: 'Change',
    selectedTab: _tab,
    onTabSelected: (value) => setState(() => _tab = value),
    emptyMessage: 'No addresses found',
    loading: false,
    scrollController: _scrollController,
    itemCount: _tab == 'Receive' ? 5 : 2,
    itemBuilder: (context, index) {
      final used = index == 0;
      final address = 'bc1q-demo-${_tab.toLowerCase()}-$index';
      return AddressDetailCard(
        usageLabel: used ? 'Used' : 'Unused',
        indexLabel: 'Index: $index',
        balanceLabel: 'Balance: ',
        address: Semantics(
          button: true,
          child: InkWell(
            onTap: () {},
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                child: BullText(
                  address,
                  style: context.bullType.subtitle.copyWith(
                    fontWeight: FontWeight.w500,
                    color: context.bull.primary,
                    decoration: TextDecoration.underline,
                    decorationStyle: TextDecorationStyle.dotted,
                  ),
                ),
              ),
            ),
          ),
        ),
        balance: BullText(
          used ? '125,000 sats' : '0 sats',
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
      );
    },
  );
}
