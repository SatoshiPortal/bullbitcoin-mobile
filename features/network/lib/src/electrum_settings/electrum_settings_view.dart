import '../network_l10n.dart';
import 'widgets/add_custom_server_button.dart';
import 'widgets/draggable_server_list.dart';
import 'widgets/set_advanced_options_bottom_sheet.dart';
import 'widgets/tor_proxy_error_banner.dart';
import 'presentation/electrum_settings_bloc.dart';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullRefreshIndicatorState;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ElectrumSettingsView extends StatefulWidget {
  const ElectrumSettingsView({super.key});

  @override
  State<ElectrumSettingsView> createState() => _ElectrumSettingsViewState();
}

class _ElectrumSettingsViewState extends State<ElectrumSettingsView> {
  final _indicator = GlobalKey<BullRefreshIndicatorState>();

  @override
  Widget build(BuildContext context) {
    final isLoading = context.select(
      (ElectrumSettingsBloc bloc) => bloc.state.isLoading,
    );
    final isLiquid = context.select(
      (ElectrumSettingsBloc bloc) => bloc.state.isLiquid,
    );

    final bloc = context.read<ElectrumSettingsBloc>();
    void reload() {
      bloc.add(ElectrumSettingsLoaded(isLiquid: bloc.state.isLiquid));
    }

    return NetworkSettingsPage(
      title: context.loc.electrumTitle,
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      refreshLabel: context.loc.networkRefreshServers,
      onRefresh: isLoading
          ? null
          : () => _indicator.currentState?.requestRefresh(),
      busy: isLoading,
      bottom: const NetworkServerBottomBar(button: AddCustomServerButton()),
      body: NetworkServerBody(
        indicatorKey: _indicator,
        onRefresh: () async {
          reload();
          await bloc.stream.firstWhere((state) => !state.isLoadingData);
        },
        chains: {
          context.loc.electrumNetworkBitcoin,
          context.loc.electrumNetworkLiquid,
        },
        selectedChain: isLiquid
            ? context.loc.electrumNetworkLiquid
            : context.loc.electrumNetworkBitcoin,
        onChainSelected: (value) {
          context.read<ElectrumSettingsBloc>().add(
            ElectrumSettingsLoaded(
              isLiquid: value == context.loc.electrumNetworkLiquid,
            ),
          );
        },
        advancedLabel: context.loc.electrumAdvancedOptions,
        onAdvanced: () => SetAdvancedOptionsBottomSheet.show(context),
        children: const [TorProxyErrorBanner(), DraggableServerList()],
      ),
    );
  }
}
