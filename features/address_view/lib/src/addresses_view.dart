import 'package:address_view_pages/address_view_pages.dart'
    show AddressChangeNotice, AddressesPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'presentation/address_view_bloc.dart';
import 'presentation/address_view_failure_l10n.dart';
import 'presentation/address_view_l10n.dart';
import 'address_card.dart';

class AddressesView extends StatefulWidget {
  const AddressesView({super.key, required this.walletId});

  final String walletId;

  @override
  State<AddressesView> createState() => _AddressesViewState();
}

class _AddressesViewState extends State<AddressesView> {
  late final ScrollController _scrollController;
  bool showChangeAddresses = false;
  late String selectedTab;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      selectedTab = context.loc.addressViewReceiveType;
      _initialized = true;
    }
  }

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
            title: context.loc.addressViewAddressesTitle,
            receiveLabel: context.loc.addressViewReceiveType,
            changeLabel: context.loc.addressViewChangeType,
            selectedTab: selectedTab,
            onTabSelected: (value) {
              final change = value == context.loc.addressViewChangeType;
              if (change && context.read<AddressViewBloc>().state.isLiquid) {
                AddressChangeNotice.show(
                  context,
                  child: AddressChangeNotice(
                    title: context.loc.comingSoonTitle,
                    description:
                        context.loc.addressViewChangeAddressesDescription,
                    okLabel: context.loc.okButton,
                  ),
                );
              }
              setState(() {
                selectedTab = change
                    ? context.loc.addressViewChangeType
                    : context.loc.addressViewReceiveType;
                showChangeAddresses = change;
              });
            },
            loading: state.isLoading,
            emptyMessage: showChangeAddresses && state.isLiquid
                ? context.loc.addressViewChangeAddressesComingSoon
                : context.loc.addressViewNoAddressesFound,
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
