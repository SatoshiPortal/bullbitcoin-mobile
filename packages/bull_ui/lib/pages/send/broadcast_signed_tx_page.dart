import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Paste a signed transaction, review it, or show the broadcast confirmation.
class BroadcastSignedTxPage extends StatelessWidget {
  const BroadcastSignedTxPage({
    super.key,
    required this.title,
    required this.pasteHint,
    required this.cameraLabel,
    required this.nfcLabel,
    required this.pushTxLabel,
    required this.broadcastLabel,
    required this.doneLabel,
    required this.onBack,
    required this.onPaste,
    required this.onCamera,
    required this.onNfc,
    required this.onScanPushTx,
    required this.onDone,
    this.review,
    this.success,
    this.error,
    this.showPushTx = false,
    this.onSharePushTx,
    this.onBroadcast,
    this.broadcastingLabel,
  });

  final String title;
  final String pasteHint;
  final String cameraLabel;
  final String nfcLabel;
  final String pushTxLabel;
  final String broadcastLabel;
  final String doneLabel;
  final VoidCallback onBack;
  final ValueChanged<String> onPaste;
  final VoidCallback? onCamera;
  final VoidCallback? onNfc;
  final VoidCallback? onScanPushTx;
  final VoidCallback onDone;
  final Widget? review;
  final Widget? success;
  final String? error;
  final bool showPushTx;
  final VoidCallback? onSharePushTx;
  final VoidCallback? onBroadcast;
  final String? broadcastingLabel;

  @override
  Widget build(BuildContext context) {
    final reviewing = review != null;
    final entering = !reviewing && success == null;

    return Scaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: title, onBack: onBack),
      ),
      // Pin actions so the review error does not move them.
      bottomNavigationBar: entering
          ? SafeArea(child: _inputActions())
          : reviewing
          ? SafeArea(child: _broadcastActions())
          : const SizedBox.shrink(),
      body: SingleChildScrollView(
        child: Column(
          children: [
            if (entering)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: BullPasteInput(
                  text: '',
                  hint: pasteHint,
                  onChanged: onPaste,
                ),
              ),
            ?review,
            if (error case final message? when success == null) ...[
              const Gap(16),
              if (reviewing)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: context.appColors.error,
                        size: 20,
                      ),
                      const Gap(8),
                      Expanded(child: _errorText(context, message)),
                    ],
                  ),
                )
              else
                _errorText(context, message),
            ],
            if (success case final content?) ...[
              content,
              Padding(
                padding: const EdgeInsets.only(left: 100, right: 100),
                child: BullButton.primary(label: doneLabel, onPressed: onDone),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _errorText(BuildContext context, String message) => BullText(
    message,
    style: context.bullType.body,
    color: context.appColors.error,
  );

  Widget _inputActions() => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullButton.secondary(
          label: cameraLabel,
          onPressed: onCamera,
          iconData: Icons.qr_code_scanner,
        ),
        const Gap(8),
        BullButton.secondary(
          label: nfcLabel,
          onPressed: onNfc,
          iconData: Icons.nfc,
        ),
        const Gap(8),
        BullButton.secondary(
          label: pushTxLabel,
          onPressed: onScanPushTx,
          iconData: Icons.contactless_outlined,
        ),
      ],
    ),
  );

  Widget _broadcastActions() => Padding(
    padding: const EdgeInsets.all(BullSpacing.page),
    child: switch (broadcastingLabel) {
      final label? => Semantics(
        label: label,
        liveRegion: true,
        child: const BullShimmerLine(height: BullSizes.button),
      ),
      null => BullActionStack(
        primary: BullStackAction(label: broadcastLabel, onPressed: onBroadcast),
        secondary: [
          if (showPushTx)
            BullStackAction(label: pushTxLabel, onPressed: onSharePushTx),
        ],
      ),
    },
  );
}
