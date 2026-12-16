import 'dart:ui' show SemanticsRole;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class WalletDetailScaffold extends StatelessWidget {
  final String walletName;
  final String settingsTooltip;
  final VoidCallback? onSettings;
  final bool isLoading;
  final String unavailableMessage;
  final Widget? body;
  final Widget bottomActions;
  final VoidCallback? onBack;

  const WalletDetailScaffold({
    super.key,
    required this.walletName,
    required this.settingsTooltip,
    required this.onSettings,
    required this.isLoading,
    required this.unavailableMessage,
    required this.body,
    required this.bottomActions,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: walletName.isEmpty
          ? const BullShimmerLine(width: 150)
          : BullText(
              walletName,
              style: context.bullType.subtitle.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
      actions: [
        IconButton(
          tooltip: settingsTooltip,
          onPressed: onSettings,
          icon: Image(
            image: BullBrandAssets.settings,
            width: 24,
            height: 24,
            color: context.bull.onSurface,
          ),
        ),
      ],
    ),
    body: isLoading
        ? Semantics(
            container: true,
            liveRegion: true,
            role: SemanticsRole.loadingSpinner,
            child: const BullShimmerBox(height: 100),
          )
        : body ??
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(unavailableMessage, textAlign: TextAlign.center),
                ),
              ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 16),
        child: bottomActions,
      ),
    ),
  );
}
