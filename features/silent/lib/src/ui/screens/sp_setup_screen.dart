import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton, BullTypographyX, Gap;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_setup_cubit.dart';
import 'package:silent/src/presentation/sp_setup_state.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:silent/src/ui/widgets/sp_backend_config_form.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class SpSetupScreen extends StatelessWidget {
  const SpSetupScreen({super.key, required this.successRedirectPath});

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
        final loc = context.silentLoc;
        return SpSetupView(
          title: loc.silentSetupTitle,
          isBusy: state.isCreating || state.isFetchingDefaults,
          form: SpBackendConfigForm<SpSetupState>(
            state: state,
            isBusy: state.isCreating,
            onFetchDefaults: cubit.fetchRegtestDefaults,
            onBlindbitChanged: cubit.setBlindbitUrl,
            onTestBlindbit: cubit.testBlindbit,
            onElectrumChanged: cubit.setElectrumUrl,
            onTestElectrum: cubit.testElectrum,
            networkField: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.silentLoc.silentNetworkLabel,
                  style: context.bullType.body,
                ),
                const Gap(4),
                Text(state.network.name),
              ],
            ),
            extraFields: SpScanStartOptions(
              label: loc.silentSetupScanStartLabel,
              selected: state.scanStart.index,
              onChanged: state.isCreating
                  ? null
                  : (index) => cubit.setScanStart(SpScanStart.values[index]),
              options: [
                (
                  title: loc.silentSetupScanFromNowTitle,
                  subtitle: loc.silentSetupScanFromNowSubtitle,
                ),
                (
                  title: loc.silentSetupScanEarlierTitle,
                  subtitle: loc.silentSetupScanEarlierSubtitle,
                ),
              ],
            ),
            submit: BullButton.primary(
              onPressed: (!state.canCreate) ? null : cubit.create,
              label: context.silentLoc.silentCreateButton,
            ),
          ),
        );
      },
    );
  }
}
