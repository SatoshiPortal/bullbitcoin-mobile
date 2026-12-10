import 'package:btc_map/src/map_types.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'package:btc_map/src/presentation/map_localizations_x.dart';
import 'package:btc_map/src/presentation/map_cubit.dart';
import 'package:btc_map/src/presentation/map_failure_l10n.dart';
import 'package:btc_map/src/presentation/map_state.dart';
import 'package:btc_map/src/ui/widgets/merchant_details_sheet.dart';
import 'package:btc_map/src/ui/widgets/merchant_list_sheet.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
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
        title: context.btcMapLoc.merchantMapTitle,
        onBack: () => context.pop(),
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
        blockingFailure: state.isBlockingFailure
            ? state.failure?.toTranslated(context)
            : null,
        retryLabel: context.btcMapLoc.retry,
        onRetry: context.read<MapCubit>().refresh,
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
}
