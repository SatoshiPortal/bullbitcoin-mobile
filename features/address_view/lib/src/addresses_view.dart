import 'package:address_view_pages/address_view_pages.dart'
    show AddressesPage, AddressesTab;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'presentation/address_view_bloc.dart';
import 'presentation/address_view_failure_l10n.dart';
import 'address_card.dart';

class AddressesView extends StatefulWidget {
  const AddressesView({super.key, required this.walletId});

  final String walletId;

  @override
  State<AddressesView> createState() => _AddressesViewState();
}

class _AddressesViewState extends State<AddressesView> {
  late final ScrollController _scrollController;
  var selectedTab = AddressesTab.receive;
  bool get showChangeAddresses => selectedTab == AddressesTab.change;

  @override
  void initState() {
    super.initState();
    context.read<AddressViewBloc>().add(
      const AddressViewEvent.loadInitialAddresses(),
    );
    _scrollController = ScrollController()..addListener(_onScroll);
  }

  void _onScroll() {
    final bloc = context.read<AddressViewBloc>();
    final threshold = _scrollController.position.maxScrollExtent * 0.8;
    if (_scrollController.position.pixels >= threshold) {
      if (showChangeAddresses) {
        bloc.add(const AddressViewEvent.loadMoreChangeAddresses());
      } else {
        bloc.add(const AddressViewEvent.loadMoreReceiveAddresses());
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<AddressViewBloc, AddressViewState>(
        builder: (context, state) {
          final addresses = showChangeAddresses
              ? state.changeAddresses
              : state.receiveAddresses;
          final failure = showChangeAddresses
              ? state.changeAddressesFailure
              : state.receiveAddressesFailure;
          return AddressesPage(
            isLiquid: state.isLiquid,
            selectedTab: selectedTab,
            onTabSelected: (tab) => setState(() => selectedTab = tab),
            loading: state.isLoading,
            errorMessage: failure?.toTranslated(context),
            scrollController: _scrollController,
            itemCount: addresses.length,
            itemBuilder: (_, index) {
              final address = addresses[index];
              return AddressCard(
                isUsed: address.isUsed,
                address: address.address,
                index: address.index,
                balanceSat: address.balanceSat,
                labels: address.labels,
              );
            },
          );
        },
      );
}
