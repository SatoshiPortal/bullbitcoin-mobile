import '../generated/l10n/import_localizations.dart' show ImportLocalizations;

import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullThemeX, BullTopBar;
import 'package:material_ui/material_ui.dart';

class ImportMnemonicPage extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onBack;
  final Widget entry;

  const ImportMnemonicPage({
    super.key,
    required this.isLoading,
    required this.onBack,
    required this.entry,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.bull.background,
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(
        title: ImportLocalizations.of(context).importWalletRecoveryPhrase,
        color: context.bull.background,
        onBack: onBack,
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(trigger: isLoading),
      ),
    ),
    body: Stack(
      children: [
        // The entry owns its scroll and keyboard and fills the available height.
        Positioned.fill(
          child: Padding(padding: const EdgeInsets.only(top: 8), child: entry),
        ),
        if (isLoading)
          Positioned.fill(child: ColoredBox(color: context.bull.overlay)),
      ],
    ),
  );
}
