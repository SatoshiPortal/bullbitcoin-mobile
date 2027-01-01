import '../generated/l10n/signers_localizations.dart';

import 'package:bull_ui/bull_ui.dart';

/// Builds the QR the signer scans, given the page's accessible name for it.
typedef ShowPsbtQrBuilder = Widget Function(
  BuildContext context,
  String semanticsLabel,
);

/// A signer-readable QR frame with the same size and quiet zone in every view.
class ShowPsbtQrCode extends StatelessWidget {
  final String data;
  final String semanticsLabel;

  const ShowPsbtQrCode({
    super.key,
    required this.data,
    required this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) =>
      BullQrCode(data: data, size: 300, semanticsLabel: semanticsLabel);
}

/// The signer handoff. Encoding and displaying the animated QR stays with
/// the caller, as do NFC, device instructions and the handoff result.
class ShowPsbtPage extends StatelessWidget {
  const ShowPsbtPage({
    super.key,
    required this.onDone,
    this.onBack,
    this.qrBuilder,
    this.onNfc,
    this.onInstructions,
  });

  final VoidCallback? onBack;
  final VoidCallback onDone;
  final ShowPsbtQrBuilder? qrBuilder;
  final VoidCallback? onNfc;
  final VoidCallback? onInstructions;

  @override
  Widget build(BuildContext context) {
    final copy = SignersLocalizations.of(context);
    return BullPageShell(
      title: copy.psbtFlowSignTransaction,
      onBack: onBack,
      body: Column(
        children: [
          if (qrBuilder case final build?) ...[
            build(context, copy.receiveQRCode),
            const Gap(16),
          ],
          if (onNfc case final nfc?) ...[
            BullButton.secondary(
              size: BullButtonSize.small,
              label: copy.psbtFlowSignViaNfc,
              onPressed: nfc,
            ),
            const Gap(16),
          ],
          if (onInstructions case final instructions?)
            BullButton.secondary(
              size: BullButtonSize.small,
              label: copy.psbtFlowInstructions,
              onPressed: instructions,
            ),
        ],
      ),
      footer: BullButton.primary(label: copy.psbtFlowDone, onPressed: onDone),
    );
  }
}
