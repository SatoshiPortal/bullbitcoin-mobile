import 'package:btc_map/src/map_types.dart';
import 'package:btc_map_pages/btc_map_pages.dart' show MerchantMapPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'package:btc_map/src/presentation/map_localizations_x.dart';
import 'package:btc_map/src/presentation/map_cubit.dart';
import 'package:btc_map/src/presentation/map_failure_l10n.dart';
import 'package:btc_map/src/presentation/map_state.dart';
import 'package:btc_map/src/merchant_display_x.dart';
import 'package:btc_map/src/widgets/merchant_details_sheet.dart';
import 'package:btc_map/src/widgets/merchant_list_sheet.dart';

class MapView extends StatefulWidget {
  const MapView({super.key});

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  final _mapController = BullMapController();
  bool _isPreparingPins = false;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<MapCubit, MapState>(
      listenWhen: (previous, current) =>
          current.failure != null &&
          previous.failure != current.failure &&
          current.merchants.isNotEmpty,
      listener: (context, state) => BullSnackBar.show(
        context,
        message: context.btcMapLoc.merchantMapShowingSavedData,
        actionLabel: context.btcMapLoc.retry,
        onAction: () => context.read<MapCubit>().refresh(),
      ),
      builder: (context, state) => MerchantMapPage(
        onBack: () => context.pop(),
        filterActive: state.category != null,
        onFilter: () => _showFilterSheet(context, state),
        map: BullMapView(
          merchants: state.mapMerchants,
          controller: _mapController,
          initialCenter: state.initialCenter,
          onMerchantTap: _showMerchant,
          onPreparingChanged: (preparing) {
            if (mounted && _isPreparingPins != preparing) {
              setState(() => _isPreparingPins = preparing);
            }
          },
          onViewportChanged: context.read<MapCubit>().viewportChanged,
        ),
        syncing: state.isSyncing || _isPreparingPins,
        failure: switch ((state.isBlockingFailure, state.failure)) {
          (true, final failure?) => (
            message: failure.toTranslated(context),
            onRetry: context.read<MapCubit>().refresh,
          ),
          _ => null,
        },
        merchantList: MerchantListSheet(
          // Keyed so the failure card coming and going does not
          // rebuild the sheet and lose its position.
          key: const ValueKey('merchant-list-sheet'),
          onMerchantSelected: _openFromList,
        ),
      ),
    );
  }

  Future<void> _openFromList(Merchant merchant) async {
    await _mapController.focus(merchant.location);
    await _showMerchant(merchant);
  }

  Future<void> _showMerchant(Merchant merchant) async {
    if (!mounted) return;
    await showMerchantDetailsSheet(context, merchant);
  }

  bool _showsCategory(MapState state, MerchantCategory? category) =>
      category == null ||
      category == state.category ||
      state.listing.isZoomedOut ||
      state.listing.categories.contains(category);

  Future<void> _showFilterSheet(BuildContext context, MapState state) async {
    final cubit = context.read<MapCubit>();
    final categories = <MerchantCategory?>[
      null,
      ...MerchantCategory.values,
    ].where((c) => _showsCategory(state, c)).toList();
    await BullFilterSheet.show<MerchantCategory?>(
      context: context,
      selection: state.category,
      isActive: (category) => category != null,
      clear: (_) => null,
      onChanged: cubit.selectCategory,
      groups: (selected, select) => [
        BullFilterGroup<MerchantCategory?>.single(
          selected: selected,
          options: {
            for (final category in categories)
              category: category.label(context),
          },
          onChanged: select,
        ),
      ],
    );
  }
}
