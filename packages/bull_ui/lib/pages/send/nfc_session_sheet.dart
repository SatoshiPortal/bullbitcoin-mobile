import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/feedback/nfc_polling_animation.dart';

/// The in-place NFC reader, distinct from the PushTx scanner route.
class NfcSessionSheet extends StatelessWidget {
  final String title;
  final Widget scanner;

  const NfcSessionSheet({
    super.key,
    required this.title,
    required this.scanner,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required Widget scanner,
  }) => BullBottomSheet.show<void>(
    context: context,
    isDismissible: true,
    child: NfcSessionSheet(title: title, scanner: scanner),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      height: 450,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: context.bull.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.bullShapes.sheet),
        ),
      ),
      child: Column(
        children: [
          Semantics(
            header: true,
            child: BullText(
              title,
              style: context.bullType.subtitle.copyWith(
                fontWeight: FontWeight.w400,
              ),
              color: context.bull.text,
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(child: scanner),
        ],
      ),
    ),
  );
}

class NfcSessionPolling extends StatelessWidget {
  const NfcSessionPolling({super.key});

  @override
  Widget build(BuildContext context) => const NfcPollingAnimation();
}
