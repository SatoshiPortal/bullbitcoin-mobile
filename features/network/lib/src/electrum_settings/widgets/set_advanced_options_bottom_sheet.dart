import 'package:network_pages/network_pages.dart';
import 'package:electrum/electrum.dart' show ElectrumOptions;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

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
          final options = state.advancedOptions;
          return ElectrumAdvancedSheet(
            saved: (
              stopGap: options?.stopGap.toString() ?? '',
              timeout: options?.timeout.toString() ?? '',
              retry: options?.retry.toString() ?? '',
              validateDomain: options?.validateDomain ?? true,
            ),
            stopGapMax: ElectrumOptions.maxStopGap,
            timeoutMax: ElectrumOptions.maxTimeout,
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
