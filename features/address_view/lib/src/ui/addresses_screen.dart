import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullShapesX,
        BullText,
        BullTextRole,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../presentation/address_view_bloc.dart';
import '../presentation/address_view_failure_l10n.dart';
import '../presentation/address_view_l10n.dart';
import 'address_card.dart';

class AddressesScreen extends StatefulWidget {
  const AddressesScreen({super.key, required this.walletId});

  final String walletId;

  @override
  State<AddressesScreen> createState() => _AddressesScreenState();
}

class _AddressesScreenState extends State<AddressesScreen> {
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
          return AddressesView(
            title: context.loc.addressViewAddressesTitle,
            receiveLabel: context.loc.addressViewReceiveType,
            changeLabel: context.loc.addressViewChangeType,
            selectedTab: selectedTab,
            onTabSelected: (value) {
              final change = value == context.loc.addressViewChangeType;
              if (change && context.read<AddressViewBloc>().state.isLiquid) {
                BullBottomSheet.show<void>(
                  context: context,
                  child: _ChangeAddressesNotice(
                    description:
                        context.loc.addressViewChangeAddressesDescription,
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

class _ChangeAddressesNotice extends StatelessWidget {
  const _ChangeAddressesNotice({required this.description});

  final String description;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: context.bull.outline.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(context.bullShapes.dot),
              ),
            ),
            const Gap(24),
            Semantics(
              header: true,
              child: BullText(
                context.loc.comingSoonTitle,
                role: BullTextRole.subtitle,
                fontWeight: FontWeight.bold,
                textAlign: TextAlign.center,
              ),
            ),
            const Gap(8),
            Text(
              description,
              style: context.bullType.body.copyWith(
                color: context.bull.onSurface.withValues(alpha: 0.7),
              ),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const Gap(24),
            BullButton.secondary(
              label: context.loc.okButton,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
