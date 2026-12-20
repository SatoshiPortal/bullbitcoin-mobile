import 'package:bull_ui/app_theme.dart' show ThemeEx;
import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullTopBar, BullUiLocalizations;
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
    backgroundColor: context.appColors.background,
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(
        title: BullUiLocalizations.of(context).importWalletRecoveryPhrase,
        color: context.appColors.background,
        onBack: onBack,
      ),
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(3),
        child: BullFadingLinearProgress(
          height: 3,
          trigger: isLoading,
          backgroundColor: context.appColors.background,
          foregroundColor: context.appColors.primary,
        ),
      ),
    ),
    body: Stack(
      children: [
        // The entry owns its scroll and keyboard and fills the available height.
        Positioned.fill(
          child: Padding(padding: const EdgeInsets.only(top: 8), child: entry),
        ),
        if (isLoading)
          Positioned.fill(child: ColoredBox(color: context.appColors.overlay)),
      ],
    ),
  );
}
