import 'package:bull_ui/app_theme.dart' show ThemeEx;
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullPasteInput, BullText, BullTopBar, Gap;
import 'package:material_ui/material_ui.dart';

class ImportWatchOnlyPage extends StatelessWidget {
  final String title;
  final String pasteHint;
  final String scanLabel;
  final String input;
  final String? error;
  final Widget? details;
  final VoidCallback onBack;
  final VoidCallback onScan;
  final ValueChanged<String> onPaste;

  const ImportWatchOnlyPage({
    super.key,
    required this.title,
    required this.pasteHint,
    required this.scanLabel,
    required this.input,
    required this.onBack,
    required this.onScan,
    required this.onPaste,
    this.error,
    this.details,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      flexibleSpace: BullTopBar(onBack: onBack, title: title),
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
                  hint: pasteHint,
                  onChanged: onPaste,
                ),
                const Gap(32),
                Column(
                  children: [
                    const Gap(12),
                    BullButton.secondary(
                      label: scanLabel,
                      onPressed: onScan,
                      iconData: Icons.qr_code_scanner,
                    ),
                    const Gap(12),
                  ],
                ),
              ],
              if (error case final error?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: BullText(
                    error,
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
