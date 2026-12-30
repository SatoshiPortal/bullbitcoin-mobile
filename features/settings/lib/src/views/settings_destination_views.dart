import 'package:bull_ui/bull_ui.dart'
    show
        BullSnackBar,
        SettingsExperimentalFeatureRow,
        SettingsListGroup,
        SettingsListPage,
        SettingsListSection,
        SettingsNamedControl;
import 'package:settings_pages/settings_pages.dart'
    show confirmSettingsChangeInSheet;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ark_pages/ark_pages.dart' show arkLocalizationsOf;
import 'package:silent/silent.dart' show SilentAvailability, SilentNavigation;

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
  bool _togglingSilent = false;

  @override
  void initState() {
    super.initState();
    final cubit = context.read<SettingsCubit>();
    if (cubit.state.isSuperuser == true) cubit.checkSpWalletSetup();
  }

  Future<void> _onSilentToggled(
    BuildContext context,
    SilentAvailability silent,
    bool enabled,
  ) async {
    if (_togglingSilent) return;
    setState(() => _togglingSilent = true);
    try {
      final cubit = context.read<SettingsCubit>();
      if (!enabled) {
        final loc = context.loc;
        if (!await confirmSettingsChangeInSheet(
          context,
          title: loc.settingsSilentExperimentalOffTitle,
          message: loc.settingsSilentExperimentalOffMessage,
          confirmLabel: loc.settingsExperimentalTurnOff,
          cancelLabel: loc.errorReportingCancelButton,
        )) {
          return;
        }
        if (!context.mounted) return;
        await cubit.setSilentExperimental(false);
        return;
      }

      await cubit.setSilentExperimental(true);
      if (!context.mounted || silent.enabled != true) return;
      if (cubit.state.isSpWalletSetup) return;
      await SilentNavigation.openSetup(context);
      // Never revoke here: revoking deletes the account directory and its
      // backups, and a missing or unreadable config cannot prove that no
      // account exists. Turning the switch off goes through the confirmation.
      await cubit.refreshSpWalletSetup();
    } finally {
      if (mounted) setState(() => _togglingSilent = false);
    }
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
    final switches = DeveloperSwitchesScope.of(context);
    final ark = switches?.ark;
    final silent = switches?.silent;
    final arkTitle = arkLocalizationsOf(context).title;
    VoidCallback? openFeature(SettingsItemId id) {
      for (final item in items) {
        if (item.id == id) return () => item.open(context);
      }
      return null;
    }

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
                if (experimental) ...[
                  if (ark != null && ark.showSwitch && ark.enabled != null)
                    SettingsExperimentalFeatureRow(
                      icon: Icons.account_balance_wallet_outlined,
                      title: arkTitle,
                      openLabel: loc.settingsOpenExperimentalFeature(arkTitle),
                      enabled: ark.enabled == true,
                      onOpen: openFeature(SettingsItemId.ark),
                      onChanged: ark.busy
                          ? null
                          : context.read<SettingsCubit>().setArkExperimental,
                    ),
                  if (silent != null &&
                      silent.showSwitch &&
                      silent.enabled != null)
                    SettingsExperimentalFeatureRow(
                      icon: Icons.visibility_off_outlined,
                      title: loc.settingsSilentPaymentsTitle,
                      openLabel: loc.settingsOpenExperimentalFeature(
                        loc.settingsSilentPaymentsTitle,
                      ),
                      enabled: silent.enabled == true,
                      onOpen: openFeature(SettingsItemId.sp),
                      onChanged: silent.busy || _togglingSilent
                          ? null
                          : (enabled) =>
                                _onSilentToggled(context, silent, enabled),
                    ),
                  for (final build
                      in switches?.switches ?? const <WidgetBuilder>[])
                    build(context),
                ],
                for (final item in items.inOrder(
                  SettingsItemSection.experimental,
                  const [
                    SettingsItemId.testnetCredentials,
                    SettingsItemId.regtestCredentials,
                  ],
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
