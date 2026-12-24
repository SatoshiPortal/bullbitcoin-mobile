import 'package:network_pages/network_pages.dart'
    show ElectrumAdvancedSheet, showNetworkServerSheet;
import 'package:electrum/electrum.dart' show ElectrumOptions;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../network_l10n.dart';
import '../../tor_settings/public/tor_settings_bottom_sheet.dart';
import '../../tor_settings/public/tor_settings_scope.dart';
import '../presentation/electrum_settings_bloc.dart';
import '../presentation/electrum_settings_failure_l10n.dart';

bool shouldShowTorInAdvancedOptions(ElectrumSettingsState state) =>
    !state.isLiquid && state.hasActiveCustomBitcoinOnionServer;

class SetAdvancedOptionsBottomSheet extends StatelessWidget {
  const SetAdvancedOptionsBottomSheet({super.key});

  static Future<void> show(BuildContext context) {
    final bloc = context.read<ElectrumSettingsBloc>();
    return showNetworkServerSheet<void>(
      context,
      TorSettingsScope.provideFrom(
        context: context,
        child: BlocProvider.value(
          value: bloc,
          child: const SetAdvancedOptionsBottomSheet(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<ElectrumSettingsBloc, ElectrumSettingsState>(
        listenWhen: (previous, current) =>
            previous.isSavingAdvancedOptions &&
            !current.isSavingAdvancedOptions &&
            current.advancedOptionsError == null,
        listener: (context, state) => Navigator.of(context).pop(),
        builder: (context, state) {
          final loc = context.loc;
          final options = state.advancedOptions;
          return ElectrumAdvancedSheet(
            saved: (
              stopGap: options?.stopGap.toString() ?? '',
              timeout: options?.timeout.toString() ?? '',
              retry: options?.retry.toString() ?? '',
              validateDomain: options?.validateDomain ?? true,
            ),
            copy: (
              title: loc.electrumAdvancedOptions,
              close: loc.electrumCloseTooltip,
              done: loc.doneButton,
              confirm: loc.save,
              reset: loc.electrumReset,
              validateDomain: loc.electrumValidateDomain,
              tor: loc.torTitle,
              invalidNumber: loc.electrumInvalidNumberError,
              highStopGap: loc.electrumStopGapHighWarning,
              lowTimeout: loc.electrumTimeoutWarning,
              stopGap: (
                label: loc.electrumStopGap,
                description: loc.electrumStopGapDescription,
                empty: loc.electrumStopGapEmptyError,
                tooLow: loc.electrumStopGapNegativeError,
                tooHigh: loc.electrumStopGapTooHighError(
                  '${ElectrumOptions.maxStopGap}',
                ),
                min: 0,
                max: ElectrumOptions.maxStopGap,
              ),
              timeout: (
                label: loc.electrumTimeout,
                description: null,
                empty: loc.electrumTimeoutEmptyError,
                tooLow: loc.electrumTimeoutPositiveError,
                tooHigh: loc.electrumTimeoutTooHighError(
                  '${ElectrumOptions.maxTimeout}',
                ),
                min: 1,
                max: ElectrumOptions.maxTimeout,
              ),
              retry: (
                label: loc.electrumRetryCount,
                description: null,
                empty: loc.electrumRetryCountEmptyError,
                tooLow: loc.electrumRetryCountNegativeError,
                tooHigh: null,
                min: 0,
                max: null,
              ),
            ),
            saving: state.isSavingAdvancedOptions,
            error: state.advancedOptionsError?.toTranslated(context),
            onTor: shouldShowTorInAdvancedOptions(state)
                ? () => TorSettingsBottomSheet.show(context)
                : null,
            onSave: (draft) => context.read<ElectrumSettingsBloc>().add(
              ElectrumAdvancedOptionsSaved(
                stopGap: draft.stopGap,
                timeout: draft.timeout,
                retry: draft.retry,
                validateDomain: draft.validateDomain,
              ),
            ),
          );
        },
      );
}
