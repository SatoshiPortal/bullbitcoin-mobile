import '../network_l10n.dart';
import 'presentation/mempool_settings_cubit.dart';
import 'presentation/mempool_settings_failure_l10n.dart';
import 'widgets/add_custom_server_button.dart';
import 'widgets/mempool_server_list.dart';

import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;
import 'package:bull_ui/bull_ui.dart'
    show BullThemeX, BullInfoCard, BullRefreshIndicatorState, Gap;

class MempoolSettingsView extends StatefulWidget {
  const MempoolSettingsView({super.key});

  @override
  State<MempoolSettingsView> createState() => _MempoolSettingsViewState();
}

class _MempoolSettingsViewState extends State<MempoolSettingsView> {
  final _indicator = GlobalKey<BullRefreshIndicatorState>();

  @override
  void initState() {
    super.initState();
    context.read<MempoolSettingsCubit>().loadData();
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<MempoolSettingsCubit>();
    final isBusy = context.select(
      (MempoolSettingsCubit cubit) =>
          cubit.state.isLoading ||
          cubit.state.isSavingServer ||
          cubit.state.isDeletingServer,
    );

    return NetworkSettingsPage(
      title: context.loc.mempoolSettingsTitle,
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      refreshLabel: context.loc.networkRefreshServers,
      onRefresh: isBusy
          ? null
          : () => _indicator.currentState?.requestRefresh(),
      busy: isBusy,
      bottom: BlocSelector<MempoolSettingsCubit, MempoolSettingsState, bool>(
        selector: (state) => !state.hasCustomServer,
        builder: (context, canAdd) => canAdd
            ? const NetworkServerBottomBar(button: AddCustomServerButton())
            : const SizedBox.shrink(),
      ),
      body: BlocBuilder<MempoolSettingsCubit, MempoolSettingsState>(
        builder: (context, state) => NetworkServerBody(
          indicatorKey: _indicator,
          onRefresh: cubit.refresh,
          chains: {
            context.loc.electrumNetworkBitcoin,
            context.loc.electrumNetworkLiquid,
          },
          selectedChain: state.network is LiquidNetwork
              ? context.loc.electrumNetworkLiquid
              : context.loc.electrumNetworkBitcoin,
          onChainSelected: (value) {
            context.read<MempoolSettingsCubit>().loadData(
              chain: value == context.loc.electrumNetworkLiquid
                  ? MempoolSettingsChain.liquid
                  : MempoolSettingsChain.bitcoin,
            );
          },
          children: [
            if (state.failure case final failure?) ...[
              const Gap(16),
              Semantics(
                label: context.loc.networkDismissError,
                button: true,
                child: BullInfoCard(
                  description: failure.toTranslated(context),
                  tagColor: context.bull.error,
                  bgColor: context.bull.errorContainer,
                  onTap: () {
                    context.read<MempoolSettingsCubit>().clearError();
                  },
                ),
              ),
            ],
            const NetworkServerListInset(child: MempoolServerList()),
          ],
        ),
      ),
    );
  }
}
