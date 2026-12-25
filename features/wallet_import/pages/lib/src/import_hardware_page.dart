import '../generated/l10n/import_localizations.dart' show ImportLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'package:scanning_pages/scanning_pages.dart' show ColdcardImportModel;

enum ImportHardwareDevice {
  coldcardQ,
  coldcardMk4,
  jade,
  keystone,
  krux,
  passport,
  seedSigner,
  specter;

  ColdcardImportModel? get coldcard => switch (this) {
    coldcardQ => ColdcardImportModel.q,
    coldcardMk4 => ColdcardImportModel.mk4,
    _ => null,
  };

  String localizedName(BuildContext context) =>
      _name(ImportLocalizations.of(context));

  String _name(ImportLocalizations loc) => switch (this) {
    coldcardQ => ColdcardImportModel.q.displayName,
    coldcardMk4 => ColdcardImportModel.mk4.displayName,
    jade => loc.importQrDeviceJadeName,
    keystone => loc.importQrDeviceKeystoneName,
    krux => loc.importQrDeviceKruxName,
    passport => loc.importQrDevicePassportName,
    seedSigner => loc.importQrDeviceSeedsignerName,
    specter => loc.importQrDeviceSpecterName,
  };
}

abstract final class ImportHardwareInstructionsSheet {
  static Future<void> show(BuildContext context, ImportHardwareDevice device) {
    final loc = ImportLocalizations.of(context);
    final (title, steps) = switch (device) {
      ImportHardwareDevice.coldcardQ => (
        loc.importColdcardQInstructionsTitle,
        [
          loc.importColdcardQStep1,
          loc.importColdcardQStep2,
          loc.importColdcardQStep3,
          loc.importColdcardQStep4,
          loc.importColdcardQStep5,
          loc.importColdcardQStep6,
          loc.importColdcardQStep7,
          loc.importColdcardQStep8,
          loc.importColdcardQStep9,
          loc.importColdcardQStep10,
          loc.importColdcardQStep11,
          loc.importColdcardQStep12,
          loc.importColdcardQStep13,
        ],
      ),
      ImportHardwareDevice.coldcardMk4 => (
        loc.importColdcardMk4InstructionsTitle,
        [
          loc.importColdcardMk4Step1,
          loc.importColdcardMk4Step2,
          loc.importColdcardMk4Step3,
          loc.importColdcardMk4Step4,
          loc.importColdcardMk4Step5,
          loc.importColdcardMk4Step6,
          loc.importColdcardMk4Step7,
          loc.importColdcardMk4Step8,
          loc.importColdcardMk4Step9,
          loc.importColdcardMk4Step10,
          loc.importColdcardMk4Step11,
          loc.importColdcardMk4Step12,
        ],
      ),
      ImportHardwareDevice.jade => (
        loc.importQrDeviceJadeInstructionsTitle,
        [
          loc.importQrDeviceJadeStep1,
          loc.importQrDeviceJadeStep2,
          loc.importQrDeviceJadeStep3,
          loc.importQrDeviceJadeStep4,
          loc.importQrDeviceJadeStep5,
          loc.importQrDeviceJadeStep6,
          loc.importQrDeviceJadeStep7,
          loc.importQrDeviceJadeStep8,
          loc.importQrDeviceJadeStep9,
          loc.importQrDeviceJadeStep10,
        ],
      ),
      ImportHardwareDevice.keystone => (
        loc.importQrDeviceKeystoneInstructionsTitle,
        [
          loc.importQrDeviceKeystoneStep1,
          loc.importQrDeviceKeystoneStep2,
          loc.importQrDeviceKeystoneStep3,
          loc.importQrDeviceKeystoneStep4,
          loc.importQrDeviceKeystoneStep5,
          loc.importQrDeviceKeystoneStep6,
          loc.importQrDeviceKeystoneStep7,
          loc.importQrDeviceKeystoneStep8,
          loc.importQrDeviceKeystoneStep9,
          loc.importQrDeviceKeystoneStep10,
        ],
      ),
      ImportHardwareDevice.krux => (
        loc.importQrDeviceKruxInstructionsTitle,
        [
          loc.importQrDeviceKruxStep1,
          loc.importQrDeviceKruxStep2,
          loc.importQrDeviceKruxStep3,
          loc.importQrDeviceKruxStep4,
          loc.importQrDeviceKruxStep5,
          loc.importQrDeviceKruxStep6,
        ],
      ),
      ImportHardwareDevice.passport => (
        loc.importQrDevicePassportInstructionsTitle,
        [
          loc.importQrDevicePassportStep1,
          loc.importQrDevicePassportStep2,
          loc.importQrDevicePassportStep3,
          loc.importQrDevicePassportStep4,
          loc.importQrDevicePassportStep5,
          loc.importQrDevicePassportStep6,
          loc.importQrDevicePassportStep7,
          loc.importQrDevicePassportStep8,
          loc.importQrDevicePassportStep9,
        ],
      ),
      ImportHardwareDevice.seedSigner => (
        loc.importQrDeviceSeedsignerInstructionsTitle,
        [
          loc.importQrDeviceSeedsignerStep1,
          loc.importQrDeviceSeedsignerStep2,
          loc.importQrDeviceSeedsignerStep3,
          loc.importQrDeviceSeedsignerStep4,
          loc.importQrDeviceSeedsignerStep5,
          loc.importQrDeviceSeedsignerStep6,
          loc.importQrDeviceSeedsignerStep7,
          loc.importQrDeviceSeedsignerStep8,
          loc.importQrDeviceSeedsignerStep9,
          loc.importQrDeviceSeedsignerStep10,
        ],
      ),
      ImportHardwareDevice.specter => (
        loc.importQrDeviceSpecterInstructionsTitle,
        [
          loc.importQrDeviceSpecterStep1,
          loc.importQrDeviceSpecterStep2,
          loc.importQrDeviceSpecterStep3,
          loc.importQrDeviceSpecterStep4,
          loc.importQrDeviceSpecterStep5,
          loc.importQrDeviceSpecterStep6,
          loc.importQrDeviceSpecterStep7,
          loc.importQrDeviceSpecterStep8,
          loc.importQrDeviceSpecterStep9,
          loc.importQrDeviceSpecterStep10,
          loc.importQrDeviceSpecterStep11,
        ],
      ),
    };
    return BullInstructionsSheet.show(
      context,
      title: title,
      instructions: steps,
    );
  }
}

enum ImportHardwareAction { camera, nfc }

typedef ImportHardwareActionData = ({
  ImportHardwareAction action,
  VoidCallback onPressed,
});

/// One hardware device's import screen (`i-hw-coldcard`): what to do on the
/// device, a link to the step-by-step instructions, and the scan actions
/// pinned at the bottom.
class ImportHardwarePage extends StatelessWidget {
  final ImportHardwareDevice device;
  final VoidCallback onInstructions;
  final ImportHardwareActionData primary;
  final ImportHardwareActionData? secondary;
  final VoidCallback onBack;

  const ImportHardwarePage({
    super.key,
    required this.device,
    required this.onInstructions,
    required this.primary,
    required this.onBack,
    this.secondary,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ImportLocalizations.of(context);
    final coldcard = device.coldcard != null;
    final name = device._name(loc);
    final headline = coldcard
        ? loc.importColdcardConnectTitle(name)
        : loc.importQrDeviceTitle(name);
    final description = coldcard
        ? loc.importColdcardConnectDescription(name)
        : loc.importQrDeviceScanPrompt(name);
    final instructionsLabel = coldcard
        ? loc.importColdcardButtonInstructions
        : loc.importQrDeviceButtonInstructions;
    String actionLabel(ImportHardwareAction action) => switch (action) {
      ImportHardwareAction.camera =>
        coldcard
            ? loc.importColdcardButtonOpenCamera
            : loc.importQrDeviceButtonOpenCamera,
      ImportHardwareAction.nfc => loc.scanNfcButton,
    };
    IconData? actionIcon(ImportHardwareAction action) => switch (action) {
      ImportHardwareAction.camera => Icons.qr_code_scanner,
      ImportHardwareAction.nfc => null,
    };
    return BullPageShell(
      title: name,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Gap(BullSpacing.lg),
          // Shown uppercase, announced in its original casing.
          Semantics(
            header: true,
            label: headline,
            child: ExcludeSemantics(
              child: Text(
                headline.toUpperCase(),
                style: context.bullType.pageTitle.copyWith(
                  color: context.bull.text,
                ),
              ),
            ),
          ),
          const Gap(BullSpacing.xs),
          Text(
            description,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          if (device == ImportHardwareDevice.jade) ...[
            const Gap(BullSpacing.md),
            BullNotice(
              body: loc.importQrDeviceJadeFirmwareWarning,
              tone: BullNoticeTone.warning,
            ),
          ],
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: BullTextLink(
              text: instructionsLabel,
              onTap: onInstructions,
              textAlign: TextAlign.center,
            ),
          ),
          const Gap(BullSpacing.xs),
          BullButton.ink(
            label: actionLabel(primary.action),
            iconData: actionIcon(primary.action),
            iconFirst: true,
            onPressed: primary.onPressed,
          ),
          if (secondary case final action?) ...[
            const Gap(BullSpacing.xs),
            BullButton.secondary(
              label: actionLabel(action.action),
              iconData: actionIcon(action.action),
              iconFirst: true,
              onPressed: action.onPressed,
            ),
          ],
        ],
      ),
    );
  }
}
