import '../generated/l10n/scanning_localizations.dart'
    show ScanningLocalizations;

import 'package:bull_ui/bull_ui.dart';

enum ColdcardImportModel {
  q('Coldcard Q'),
  mk4('Coldcard Mk4');

  final String displayName;

  const ColdcardImportModel(this.displayName);
}

sealed class NfcSessionPrompt {
  const NfcSessionPrompt();

  const factory NfcSessionPrompt.custom(String title) = _CustomPrompt;
  const factory NfcSessionPrompt.signedColdcardTransaction() =
      _SignedColdcardTransactionPrompt;
  const factory NfcSessionPrompt.importColdcard(ColdcardImportModel model) =
      _ImportColdcardPrompt;

  String localizedTitle(BuildContext context) => switch (this) {
    _CustomPrompt(:final title) => title,
    _SignedColdcardTransactionPrompt() => ScanningLocalizations.of(
      context,
    ).broadcastSignedTxColdcardNfcSheetTitle,
    _ImportColdcardPrompt(:final model) => ScanningLocalizations.of(
      context,
    ).importColdcardScanNfcSheetTitle(model.displayName),
  };
}

final class _CustomPrompt extends NfcSessionPrompt {
  final String title;
  const _CustomPrompt(this.title);
}

final class _SignedColdcardTransactionPrompt extends NfcSessionPrompt {
  const _SignedColdcardTransactionPrompt();
}

final class _ImportColdcardPrompt extends NfcSessionPrompt {
  final ColdcardImportModel model;

  const _ImportColdcardPrompt(this.model);
}

/// The in-place NFC reader, distinct from the PushTx scanner route.
class NfcSessionSheet extends StatelessWidget {
  final NfcSessionPrompt prompt;
  final Widget scanner;

  const NfcSessionSheet({
    super.key,
    required this.prompt,
    required this.scanner,
  });

  static Future<void> show(
    BuildContext context, {
    required NfcSessionPrompt prompt,
    required Widget scanner,
  }) => BullBottomSheet.show<void>(
    context: context,
    isDismissible: true,
    child: NfcSessionSheet(prompt: prompt, scanner: scanner),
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
              prompt.localizedTitle(context),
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
