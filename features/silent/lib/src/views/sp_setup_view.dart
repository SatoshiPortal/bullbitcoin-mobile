import 'dart:async';

import 'package:bull_ui/bull_ui.dart' show BullBottomSheet;
import 'package:silent_pages/silent_pages.dart'
    show
        SpBackendSubmit,
        SpBackendTestDisplay,
        SpScanStartDisplay,
        SpServerKind,
        SpServerSheet,
        SpSetupNetwork,
        SpSetupPage;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_connection_status.dart';
import 'package:silent/src/presentation/sp_failure_l10n.dart';
import 'package:silent/src/presentation/sp_setup_cubit.dart';
import 'package:silent/src/presentation/sp_setup_state.dart';
import 'package:silent/src/sp_router.dart';
import 'package:silent/src/widgets/sp_backend_config_form.dart';

class SpSetupView extends StatelessWidget {
  const SpSetupView({super.key, required this.successRedirectPath});

  final String successRedirectPath;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SpSetupCubit, SpSetupState>(
      listenWhen: (prev, curr) => !prev.created && curr.created,
      listener: (context, state) {
        if (state.scanStart != SpScanStart.earlierBlock) {
          context.go(successRedirectPath);
          return;
        }
        // An imported wallet still has to pick a start height, so it lands on
        // the scan screen. Go to the wallet first and push the scan screen on
        // top: the scan screen's back button and its post-scan pop both need
        // the wallet underneath them. Hold the router, since `go` takes this
        // listener's context out of the tree.
        final router = GoRouter.of(context);
        router.go(SpRoute.spWalletDetail.path);
        unawaited(router.push(SpRoute.spScan.path));
      },
      builder: (context, state) {
        final cubit = context.read<SpSetupCubit>();
        return SpSetupPage(
          isBusy: state.isCreating || state.isFetchingDefaults,
          isCreating: state.isCreating,
          scanStart: switch (state.scanStart) {
            SpScanStart.fromNow => SpScanStartDisplay.fromNow,
            SpScanStart.earlierBlock => SpScanStartDisplay.earlierBlock,
          },
          onScanStartChanged: state.isCreating
              ? null
              : (choice) => cubit.setScanStart(switch (choice) {
                  SpScanStartDisplay.fromNow => SpScanStart.fromNow,
                  SpScanStartDisplay.earlierBlock => SpScanStart.earlierBlock,
                }),
          servers: [
            (
              kind: SpServerKind.blindbit,
              url: state.blindbitUrl,
              status: _statusDisplay(state.blindbitStatus),
            ),
            (
              kind: SpServerKind.electrum,
              url: state.electrumUrl,
              status: _statusDisplay(state.electrumStatus),
            ),
          ],
          onEditServers: state.isCreating ? null : () => _openServers(context),
          onCreate: state.canCreate ? cubit.create : null,
          error: state.error?.toTranslated(context),
        );
      },
    );
  }

  SpBackendTestDisplay _statusDisplay(SpConnectionStatus status) =>
      switch (status) {
        SpConnectionStatus.untested => SpBackendTestDisplay.untested,
        SpConnectionStatus.testing => SpBackendTestDisplay.testing,
        SpConnectionStatus.ok => SpBackendTestDisplay.connected,
        SpConnectionStatus.failed => SpBackendTestDisplay.failed,
      };

  Future<void> _openServers(BuildContext context) {
    final cubit = context.read<SpSetupCubit>();
    return BullBottomSheet.show<void>(
      context: context,
      avoidKeyboard: true,
      child: BlocProvider.value(
        value: cubit,
        child: BlocBuilder<SpSetupCubit, SpSetupState>(
          builder: (context, state) => SpServerSheet(
            title: context.silentLoc.silentSettingsBackendConfig,
            child: SpBackendConfigForm<SpSetupState>(
              state: state,
              isBusy: state.isCreating,
              onFetchDefaults: cubit.fetchRegtestDefaults,
              onBlindbitChanged: cubit.setBlindbitUrl,
              onTestBlindbit: cubit.testBlindbit,
              onElectrumChanged: cubit.setElectrumUrl,
              onTestElectrum: cubit.testElectrum,
              networkField: SpSetupNetwork(
                label: context.silentLoc.silentNetworkLabel,
                network: state.network.name,
              ),
              submit: SpBackendSubmit(
                label: context.silentLoc.silentDoneButton,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
