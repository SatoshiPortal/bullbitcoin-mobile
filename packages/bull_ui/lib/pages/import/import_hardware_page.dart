import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullButtonSize,
        BullInfoCard,
        BullInstructionsSheet,
        BullText,
        BullThemeX,
        BullTypographyX,
        BullUiLocalizations,
        Gap;
import 'package:material_ui/material_ui.dart';

import '../send/nfc_session_sheet.dart' show ColdcardImportModel;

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

  String _name(BullUiLocalizations loc) => switch (this) {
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
    final loc = BullUiLocalizations.of(context);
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

enum ImportHardwareAction { camera, nfc, instructions }

typedef ImportHardwareActionData = ({
  ImportHardwareAction action,
  VoidCallback onPressed,
});

class ImportHardwarePage extends StatelessWidget {
  final ImportHardwareDevice device;
  final ImageProvider<Object> illustration;
  final Size layoutSize;
  final List<ImportHardwareActionData> actions;

  const ImportHardwarePage({
    super.key,
    required this.device,
    required this.illustration,
    required this.layoutSize,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    final coldcard = device.coldcard != null;
    final name = device._name(loc);
    final title = coldcard
        ? loc.importColdcardConnectTitle(name)
        : loc.importQrDeviceTitle(name);
    final description = coldcard
        ? loc.importColdcardConnectDescription(name)
        : loc.importQrDeviceScanPrompt(name);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Padding(
        padding: EdgeInsets.symmetric(horizontal: layoutSize.width * 0.05),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            BullText(
              description,
              style: context.bullType.body.copyWith(
                fontWeight: FontWeight.w500,
              ),
              textAlign: .center,
              maxLines: 2,
            ),
            if (device == ImportHardwareDevice.jade) ...[
              Gap(layoutSize.height * 0.03),
              BullInfoCard(
                description: loc.importQrDeviceJadeFirmwareWarning,
                tagColor: context.bull.warning,
                bgColor: context.bull.warningContainer,
              ),
            ],
            Gap(layoutSize.height * 0.05),
            Image(image: illustration, height: 200, width: 200),
            Gap(layoutSize.height * 0.05),
            Column(
              children: [
                for (final (index, action) in actions.indexed) ...[
                  if (index != 0) Gap(layoutSize.height * 0.02),
                  BullButton.secondary(
                    size: BullButtonSize.small,
                    label: switch (action.action) {
                      ImportHardwareAction.camera =>
                        coldcard
                            ? loc.importColdcardButtonOpenCamera
                            : loc.importQrDeviceButtonOpenCamera,
                      ImportHardwareAction.nfc => loc.scanNfcButton,
                      ImportHardwareAction.instructions =>
                        coldcard
                            ? loc.importColdcardButtonInstructions
                            : loc.importQrDeviceButtonInstructions,
                    },
                    onPressed: action.onPressed,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
