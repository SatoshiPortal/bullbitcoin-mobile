import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bull_ark/ark_ui.dart' show ArkNavigation, arkLocalizationsOf;
import 'package:primitives/primitives.dart' show Err;
import 'package:silent/silent.dart' show SilentNavigation;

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
    final switches = DeveloperSwitchesScope.of(context);
    final ark = switches?.ark;
    final silent = switches?.silent;
    final wallet = switches?.silentWallet;
    final arkTitle = arkLocalizationsOf(context).title;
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
                      onOpen: ark.effective.value
                          ? () => ArkNavigation.open(context)
                          : null,
                      onChanged: ark.busy
                          ? null
                          : (enabled) async {
                              if (await ark.setEnabled(enabled) case Err()) {
                                if (context.mounted) {
                                  BullSnackBar.show(
                                    context,
                                    message: loc.oopsSomethingWentWrong,
                                  );
                                }
                              }
                            },
                    ),
                  if (silent != null &&
                      wallet != null &&
                      silent.showSwitch &&
                      silent.enabled != null)
                    SettingsExperimentalFeatureRow(
                      icon: Icons.visibility_off_outlined,
                      title: loc.settingsSilentPaymentsTitle,
                      openLabel: loc.settingsOpenExperimentalFeature(
                        loc.settingsSilentPaymentsTitle,
                      ),
                      enabled: silent.enabled == true,
                      onOpen: silent.effective.value
                          ? () async {
                              final cubit = context.read<SettingsCubit>();
                              await SilentNavigation.openSettings(
                                context,
                                isSetUp: cubit.state.isSpWalletSetup,
                              );
                              if (context.mounted) {
                                await cubit.checkSpWalletSetup();
                              }
                            }
                          : null,
                      onChanged: silent.busy
                          ? null
                          : (enabled) async {
                              if (!enabled &&
                                  !await confirmSettingsChangeInSheet(
                                    context,
                                    title:
                                        loc.settingsSilentExperimentalOffTitle,
                                    message: loc
                                        .settingsSilentExperimentalOffMessage,
                                    confirmLabel:
                                        loc.settingsExperimentalTurnOff,
                                    cancelLabel: loc.errorReportingCancelButton,
                                  )) {
                                return;
                              }
                              if (!context.mounted) return;
                              final cubit = context.read<SettingsCubit>();
                              final result = await silent.setEnabled(
                                enabled,
                                revoke: wallet.revoke,
                              );
                              if (!context.mounted) return;
                              if (result case Err()) {
                                BullSnackBar.show(
                                  context,
                                  message: loc.oopsSomethingWentWrong,
                                );
                              }
                              await cubit.checkSpWalletSetup();
                            },
                    ),
                  for (final build
                      in switches?.switches ?? const <WidgetBuilder>[])
                    build(context),
                ],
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
