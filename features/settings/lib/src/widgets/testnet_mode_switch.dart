import 'package:settings/src/l10n.dart';
import 'package:preferences/preferences.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:bull_ui/bull_ui.dart' show BullPickerChip, BullPickerItem;
import 'package:bull_ui/pages.dart' show SettingsInlineLabel;
import 'package:primitives/primitives.dart' show RegtestProfile;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class TestnetModeSwitch extends StatelessWidget {
  const TestnetModeSwitch({
    super.key,
    @visibleForTesting
    this.regtestProfileResolver = RegtestProfile.fromBuildEnvironment,
  });

  final RegtestProfile? Function() regtestProfileResolver;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsCubit>().state.storedSettings;
    if (settings == null || settings.isSuperuser != true) {
      return const SizedBox.shrink();
    }
    final loc = context.loc;
    String nameOf(Environment environment) => switch (environment) {
      Environment.mainnet => loc.electrumMainnet,
      Environment.testnet => loc.electrumTestnet,
      Environment.regtest => loc.electrumRegtest,
    };
    if (settings.isDevModeEnabled != true) {
      return Semantics(
        enabled: false,
        child: SettingsInlineLabel(nameOf(settings.environment)),
      );
    }
    return BullPickerChip<Environment>(
      value: settings.environment,
      tooltip: loc.networkSelectorTitle,
      items: [
        BullPickerItem(
          value: Environment.mainnet,
          label: context.loc.electrumMainnet,
        ),
        BullPickerItem(
          value: Environment.testnet,
          label: context.loc.electrumTestnet,
        ),
        if (regtestProfileResolver() != null)
          BullPickerItem(
            value: Environment.regtest,
            label: context.loc.electrumRegtest,
          ),
      ],
      onChanged: (environment) =>
          context.read<SettingsCubit>().selectNetwork(environment),
    );
  }
}
