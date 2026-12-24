import 'package:signers/src/signer_device.dart';
import 'package:signers/src/signers_l10n.dart';
import 'package:signers/src/psbt_flow/show_animated_qr/show_animated_qr_widget.dart';
import 'package:signers/src/psbt_flow/show_psbt/device_instructions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:signers_pages/signers_pages.dart'
    show ShowPsbtData, ShowPsbtPage;
import 'package:get_it/get_it.dart';
import 'package:go_router/go_router.dart';

typedef WriteSignerNfc = Future<void> Function(
  BuildContext context,
  String title,
  String data,
  VoidCallback onSuccess,
);

enum PsbtHandoffResult { readyToReadSignedTransaction }

class ShowPsbtView extends StatelessWidget {
  final GetIt services;
  final String psbt;
  final WriteSignerNfc writeNfc;
  final SignerDevice? signerDevice;

  const ShowPsbtView({
    super.key,
    required this.services,
    required this.psbt,
    required this.writeNfc,
    this.signerDevice,
  });

  @override
  Widget build(BuildContext context) {
    final device = signerDevice;
    final canSignViaNfc =
        device == SignerDevice.coldcardQ || device == SignerDevice.coldcardMk4;
    final instructions = switch (device) {
      SignerDevice.coldcardQ => QrDeviceInstructions.showColdcardQInstructions,
      SignerDevice.coldcardMk4 =>
        QrDeviceInstructions.showColdcardMk4Instructions,
      SignerDevice.jade => QrDeviceInstructions.showJadeInstructions,
      SignerDevice.krux => QrDeviceInstructions.showKruxInstructions,
      SignerDevice.keystone => QrDeviceInstructions.showKeystoneInstructions,
      SignerDevice.passport => QrDeviceInstructions.showPassportInstructions,
      SignerDevice.seedsigner =>
        QrDeviceInstructions.showSeedSignerInstructions,
      SignerDevice.specter => QrDeviceInstructions.showSpecterInstructions,
      _ => null,
    };
    final loc = context.loc;
    void finish() {
      if (context.mounted) {
        context.pop(PsbtHandoffResult.readyToReadSignedTransaction);
      }
    }

    return ShowPsbtPage(
      data: ShowPsbtData(
        title: loc.psbtFlowSignTransaction,
        doneLabel: loc.psbtFlowDone,
        nfcLabel: loc.psbtFlowSignViaNfc,
        instructionsLabel: loc.psbtFlowInstructions,
      ),
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      onDone: finish,
      qr: device == null || device.supportedQrType == QrType.none
          ? null
          : ShowAnimatedQrWidget(
              key: ValueKey('${psbt.hashCode}_${device.supportedQrType}'),
              services: services,
              psbt: psbt,
              qrType: device.supportedQrType,
              showSlider: device.supportedQrType == QrType.urqr,
            ),
      onNfc: canSignViaNfc && device != null
          ? () => writeNfc(
              context,
              loc.psbtFlowSignViaNfcSheetTitle(device.displayName),
              psbt,
              finish,
            )
          : null,
      onInstructions: instructions == null ? null : () => instructions(context),
    );
  }
}
