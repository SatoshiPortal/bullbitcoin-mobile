import 'package:bull_ui/app_theme.dart' show ThemeEx;
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullPasteInput,
        BullText,
        BullTopBar,
        BullUiLocalizations,
        Gap;
import 'package:material_ui/material_ui.dart';

enum ImportWatchOnlyIssue {
  noWalletSelected,
  labelRequired,
  invalidFormat,
  importFailed,
  networkMismatch,
  alreadyExists;

  String message(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return switch (this) {
      noWalletSelected => loc.importWatchOnlyErrorNoWalletSelected,
      labelRequired => loc.importWatchOnlyErrorLabelRequired,
      invalidFormat => loc.importWatchOnlyErrorInvalidFormat,
      importFailed => loc.importWatchOnlyErrorImportFailed,
      networkMismatch => loc.importWatchOnlyErrorNetworkMismatch,
      alreadyExists => loc.importWatchOnlyErrorAlreadyExists,
    };
  }
}

class ImportWatchOnlyPage extends StatelessWidget {
  final String input;
  final ImportWatchOnlyIssue? issue;
  final Widget? details;
  final VoidCallback onBack;
  final VoidCallback onScan;
  final ValueChanged<String> onPaste;

  const ImportWatchOnlyPage({
    super.key,
    required this.input,
    required this.onBack,
    required this.onScan,
    required this.onPaste,
    this.issue,
    this.details,
  });

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: BullTopBar(
          onBack: onBack,
          title: loc.importWatchOnlyTitle,
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Center(
            child: Column(
              children: [
                const Gap(32),
                if (details case final details?)
                  details
                else ...[
                  BullPasteInput(
                    text: input,
                    hint: loc.importWatchOnlyPasteHint,
                    onChanged: onPaste,
                  ),
                  const Gap(32),
                  Column(
                    children: [
                      const Gap(12),
                      BullButton.secondary(
                        label: loc.importWatchOnlyScanQR,
                        onPressed: onScan,
                        iconData: Icons.qr_code_scanner,
                      ),
                      const Gap(12),
                    ],
                  ),
                ],
                if (issue case final issue?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: BullText(
                      issue.message(context),
                      style: TextStyle(color: context.appColors.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
