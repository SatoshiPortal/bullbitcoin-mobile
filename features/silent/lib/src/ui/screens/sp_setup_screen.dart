import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullThemeX, BullTypographyX, Gap;
import 'package:silent/src/presentation/silent_l10n.dart';
import 'package:silent/src/presentation/sp_setup_cubit.dart';
import 'package:silent/src/presentation/sp_setup_state.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:silent/src/ui/widgets/sp_backend_config_form.dart';
import 'package:silent/src/ui/widgets/sp_scan_start_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class SpSetupScreen extends StatelessWidget {
  const SpSetupScreen({super.key, required this.successRedirectPath});

  final String successRedirectPath;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.silentLoc.silentSetupTitle)),
      body: BlocConsumer<SpSetupCubit, SpSetupState>(
        listenWhen: (prev, curr) => !prev.created && curr.created,
        listener: (context, state) {
          if (state.scanStart != SpScanStart.earlierBlock) {
            context.go(successRedirectPath);
            return;
          }
          // The nested scan route puts Wallet Detail below the chooser.
          context.goNamed(SpRoute.spScan.name);
        },
        builder: (context, state) {
          final cubit = context.read<SpSetupCubit>();
          return Column(
            children: [
              if (state.isCreating || state.isFetchingDefaults)
                LinearProgressIndicator(
                  backgroundColor: context.bull.surface,
                  color: context.bull.primary,
                ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SpBackendConfigForm<SpSetupState>(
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
                    extraFields: SpScanStartSelector(
                      scanStart: state.scanStart,
                      onChanged: cubit.setScanStart,
                      isBusy: state.isCreating,
                    ),
                    submit: BullButton.primary(
                      onPressed: (!state.canCreate) ? null : cubit.create,
                      label: context.silentLoc.silentCreateButton,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
