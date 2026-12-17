import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../developer_switches.dart';
import '../l10n.dart';
import '../presentation/bloc/settings_cubit.dart';
import '../settings_item.dart';
import '../widgets/dev_mode_switch.dart';
import '../widgets/testnet_mode_switch.dart';

class AboutSettingsView extends StatelessWidget {
  const AboutSettingsView({super.key});

  @override
  Widget build(BuildContext context) => SettingsListPage(
    title: context.loc.settingsAboutTitle,
    onBack: () => Navigator.maybePop(context),
    rows: [
      SettingsListGroup(
        rows: [
          for (final item in settingsItemsOf(context).inOrder(
            SettingsItemSection.about,
            const [SettingsItemId.sourceCode, SettingsItemId.termsOfService],
          ))
            item.buildTile(context),
        ],
      ),
    ],
  );
}

class DangerZoneView extends StatefulWidget {
  const DangerZoneView({super.key});

  @override
  State<DangerZoneView> createState() => _DangerZoneViewState();
}

class _DangerZoneViewState extends State<DangerZoneView> {
  @override
  void initState() {
    super.initState();
    final cubit = context.read<SettingsCubit>();
    if (cubit.state.isSuperuser == true) cubit.checkSpWalletSetup();
  }

  @override
  Widget build(BuildContext context) {
    final (isSuperuser, experimental) = context.select(
      (SettingsCubit cubit) => (
        cubit.state.isSuperuser == true,
        cubit.state.isDevModeEnabled == true,
      ),
    );
    final loc = context.loc;
    final items = settingsItemsOf(context);
    return BlocListener<SettingsCubit, SettingsState>(
      listenWhen: (previous, current) =>
          !previous.revokeSpFailed && current.revokeSpFailed,
      listener: (context, state) => BullSnackBar.show(
        context,
        message: loc.settingsDevModeSpRevokeFailed,
      ),
      child: SettingsListPage(
        title: loc.settingsDangerZoneTitle,
        onBack: () => Navigator.maybePop(context),
        rows: [
          if (isSuperuser) ...[
            SettingsListSection(
              title: loc.settingsExperimentalSection,
              warning: true,
              rows: [
                items
                    .byId(SettingsItemId.devMode)
                    .buildTile(
                      context,
                      trailing: SettingsNamedControl(
                        label: loc.appSettingsDevModeTitle,
                        child: const DevModeSwitch(),
                      ),
                    ),
                for (final item in items.inOrder(
                  SettingsItemSection.experimental,
                  const [SettingsItemId.ark, SettingsItemId.sp],
                ))
                  item.buildTile(context),
                if (experimental)
                  for (final build in DeveloperSwitchesScope.of(context))
                    build(context),
                for (final item in items.inOrder(
                  SettingsItemSection.experimental,
                  const [SettingsItemId.testnetCredentials],
                ))
                  item.buildTile(context),
              ],
            ),
            SettingsListSection(
              title: loc.settingsDeveloperNetworkSection,
              rows: [
                items
                    .byId(SettingsItemId.testnetMode)
                    .buildTile(
                      context,
                      trailing: const TestnetModeSwitch(),
                      enabled: experimental,
                    ),
              ],
            ),
            SettingsListSection(
              title: loc.settingsSecretToolsSection,
              rows: [
                for (final item in items.inSection(
                  SettingsItemSection.secretTools,
                ))
                  item.buildTile(context),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
