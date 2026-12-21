import 'package:material_ui/material_ui.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullDialog,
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
  final accepted = await BullDialog.show<bool>(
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
class WizardSuperuserOptions extends StatefulWidget {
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
  State<WizardSuperuserOptions> createState() => _WizardSuperuserOptionsState();
}

class _WizardSuperuserOptionsState extends State<WizardSuperuserOptions> {
  final _dataBackupKey = GlobalKey();

  @override
  void didUpdateWidget(WizardSuperuserOptions oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only a row that appears while the step is open is brought into view:
    // opening the step with the network already chosen keeps its top.
    if (oldWidget.network == Environment.mainnet &&
        widget.network != Environment.mainnet) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = _dataBackupKey.currentContext;
        if (!mounted || row == null) return;
        Scrollable.ensureVisible(
          row,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: const Duration(milliseconds: 200),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = SettingsLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Gap(BullSpacing.lg),
        BullSectionHeader(title: widget.title),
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
                    value: widget.screenPrivacy,
                    onChanged: widget.onScreenPrivacyPicked,
                  ),
                ),
              ),
            ),
            if (widget.allowDeveloperNetwork)
              Semantics(
                identifier: 'wizard.network.selector',
                child: BullSettingsEntryItem(
                  icon: Icons.lan_outlined,
                  title: loc.networkSelectorTitle,
                  contentPadding: EdgeInsets.zero,
                  trailing: BullPickerChip<Environment>(
                    tooltip: loc.networkSelectorTitle,
                    value: widget.network,
                    items: [
                      BullPickerItem(
                        value: Environment.mainnet,
                        label: loc.electrumMainnet,
                      ),
                      BullPickerItem(
                        value: Environment.testnet,
                        label: loc.electrumTestnet,
                      ),
                      if (widget.regtestProfileResolver() != null)
                        BullPickerItem(
                          value: Environment.regtest,
                          label: loc.electrumRegtest,
                        ),
                    ],
                    onChanged: widget.onNetworkPicked,
                  ),
                ),
              ),
            if (widget.network != Environment.mainnet)
              Semantics(
                key: _dataBackupKey,
                identifier: 'wizard.data_backup',
                child: BullSettingsEntryItem(
                  icon: Icons.cloud_upload_outlined,
                  title: widget.dataBackupTitle,
                  subtitle: widget.dataBackupDetail,
                  subtitleMaxLines: 4,
                  contentPadding: EdgeInsets.zero,
                  trailing: BullSwitch(
                    value: widget.dataBackup,
                    semanticLabel: widget.dataBackupTitle,
                    onChanged: widget.onDataBackupPicked,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
