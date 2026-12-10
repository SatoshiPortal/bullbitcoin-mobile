import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

final class ShowPsbtData {
  const ShowPsbtData({
    required this.title,
    required this.doneLabel,
    required this.nfcLabel,
    required this.instructionsLabel,
  });

  final String title;
  final String doneLabel;
  final String nfcLabel;
  final String instructionsLabel;
}

/// The signer handoff. Encoding and displaying the animated QR stays with
/// the caller, as do NFC, device instructions and the handoff result.
class ShowPsbtView extends StatelessWidget {
  const ShowPsbtView({
    super.key,
    required this.data,
    required this.onDone,
    this.onBack,
    this.qr,
    this.onNfc,
    this.onInstructions,
  });

  final ShowPsbtData data;
  final VoidCallback? onBack;
  final VoidCallback onDone;
  final Widget? qr;
  final VoidCallback? onNfc;
  final VoidCallback? onInstructions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      automaticallyImplyLeading: false,
      title: Text(data.title),
    ),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisAlignment: .spaceBetween,
        children: [
          Column(
            children: [
              if (qr case final code?) ...[code, const Gap(16)],
              if (onNfc case final nfc?) ...[
                BullButton.secondary(
                  size: BullButtonSize.small,
                  label: data.nfcLabel,
                  onPressed: nfc,
                ),
                const Gap(16),
              ],
              if (onInstructions case final instructions?)
                BullButton.secondary(
                  size: BullButtonSize.small,
                  label: data.instructionsLabel,
                  onPressed: instructions,
                ),
            ],
          ),
          BullButton.primary(label: data.doneLabel, onPressed: onDone),
        ],
      ),
    ),
  );
}
