import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullListGroup,
        BullPickerChip,
        BullPickerItem,
        BullSectionHeader,
        BullSevenTapAction,
        BullSettingsEntryItem,
        BullSnackBar,
        BullSwitch,
        Gap,
        BullSpacing;
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show RegtestProfile;
import 'package:settings/settings.dart' show SettingsLocalizations;

/// The welcome logo, whose seven taps toggle the superuser mode.
///
/// The unlocked state lives in the wizard screen, which shows the extra rows
/// of [WizardSuperuserOptions] on the settings step.
class WizardNetworkControl extends StatelessWidget {
  const WizardNetworkControl({
    super.key,
    required this.logo,
    required this.unlocked,
    required this.onToggled,
    this.size = 48,
  });

  final ImageProvider logo;

  /// Rendered width of the logo, preserving the image's aspect ratio.
  final double size;
  final bool unlocked;

  /// Fired when the seven taps are reached, to unlock or lock again.
  final VoidCallback onToggled;

  @override
  Widget build(BuildContext context) {
    final loc = SettingsLocalizations.of(context);
    return BullSevenTapAction(
      semanticsIdentifier: 'wizard.superuser.unlock',
      label: loc.onboardingBullBitcoin,
      onActivated: () {
        onToggled();
        BullSnackBar.show(
          context,
          message: unlocked
              ? loc.settingsSuperuserModeDisabledMessage
              : loc.settingsSuperuserModeUnlockedMessage,
        );
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          widthFactor: 1,
          heightFactor: 1,
          child: Image(image: logo, width: size),
        ),
      ),
    );
  }
}

/// Asks before leaving mainnet; true when the user accepts the risk.
Future<bool> confirmDeveloperNetwork(BuildContext context) async {
  final loc = SettingsLocalizations.of(context);
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(loc.settingsDevModeWarningTitle),
      content: Text(loc.settingsDevModeWarningMessage),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(loc.settingsDevModeUnderstandButton),
        ),
      ],
    ),
  );
  return accepted == true;
}

/// The Screen Privacy and Network section appended to the settings step once
/// the superuser mode is unlocked. A pre-initialization choice; no application
/// services are opened here.
class WizardSuperuserOptions extends StatelessWidget {
  const WizardSuperuserOptions({
    super.key,
    required this.screenPrivacy,
    required this.onScreenPrivacyPicked,
    required this.network,
    required this.onNetworkPicked,
    required this.allowDeveloperNetwork,
    required this.title,
    required this.dataBackup,
    required this.onDataBackupPicked,
    required this.dataBackupTitle,
    required this.dataBackupDetail,
    @visibleForTesting
    this.regtestProfileResolver = RegtestProfile.fromBuildEnvironment,
  });

  final bool screenPrivacy;
  final ValueChanged<bool> onScreenPrivacyPicked;
  final Environment network;
  final ValueChanged<Environment> onNetworkPicked;

  /// Hides the network row where the build does not allow another network.
  final bool allowDeveloperNetwork;

  /// Section header naming the superuser rows.
  final String title;

  /// The Data backup switch, offered only once a developer network is chosen:
  /// the module applies it after startup, where superuser and the developer
  /// network are what make it effective.
  final bool dataBackup;
  final ValueChanged<bool> onDataBackupPicked;
  final String dataBackupTitle;
  final String dataBackupDetail;
  final RegtestProfile? Function() regtestProfileResolver;

  @override
  Widget build(BuildContext context) {
    final loc = SettingsLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Gap(BullSpacing.lg),
        BullSectionHeader(title: title),
        BullListGroup(
          children: [
            MergeSemantics(
              child: Semantics(
                identifier: 'wizard.screen_privacy',
                child: BullSettingsEntryItem(
                  icon: Icons.visibility_off_outlined,
                  title: loc.settingsScreenPrivacyTitle,
                  contentPadding: EdgeInsets.zero,
                  trailing: BullSwitch(
                    value: screenPrivacy,
                    onChanged: onScreenPrivacyPicked,
                  ),
                ),
              ),
            ),
            if (allowDeveloperNetwork)
              Semantics(
                identifier: 'wizard.network.selector',
                child: BullSettingsEntryItem(
                  icon: Icons.lan_outlined,
                  title: loc.networkSelectorTitle,
                  contentPadding: EdgeInsets.zero,
                  trailing: BullPickerChip<Environment>(
                    tooltip: loc.networkSelectorTitle,
                    value: network,
                    items: [
                      BullPickerItem(
                        value: Environment.mainnet,
                        label: loc.electrumMainnet,
                      ),
                      BullPickerItem(
                        value: Environment.testnet,
                        label: loc.electrumTestnet,
                      ),
                      if (regtestProfileResolver() != null)
                        BullPickerItem(
                          value: Environment.regtest,
                          label: loc.electrumRegtest,
                        ),
                    ],
                    onChanged: onNetworkPicked,
                  ),
                ),
              ),
            if (network != Environment.mainnet)
              _ScrollIntoViewOnAppear(
                child: Semantics(
                  identifier: 'wizard.data_backup',
                  child: BullSettingsEntryItem(
                    icon: Icons.cloud_upload_outlined,
                    title: dataBackupTitle,
                    subtitle: dataBackupDetail,
                    subtitleMaxLines: 4,
                    contentPadding: EdgeInsets.zero,
                    trailing: BullSwitch(
                      value: dataBackup,
                      semanticLabel: dataBackupTitle,
                      onChanged: onDataBackupPicked,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Brings its child fully into view when it first appears, so a row added
/// below the fold is not left cut by the pinned footer.
class _ScrollIntoViewOnAppear extends StatefulWidget {
  const _ScrollIntoViewOnAppear({required this.child});

  final Widget child;

  @override
  State<_ScrollIntoViewOnAppear> createState() =>
      _ScrollIntoViewOnAppearState();
}

class _ScrollIntoViewOnAppearState extends State<_ScrollIntoViewOnAppear> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 200),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
