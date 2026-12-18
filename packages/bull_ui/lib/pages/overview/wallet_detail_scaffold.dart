import 'dart:ui' show SemanticsRole;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Horizontal inset shared by the wallet detail's content and action buttons.
const walletDetailInset = 20.0;

class WalletDetailScaffold extends StatelessWidget {
  final String walletName;
  final String settingsTooltip;
  final VoidCallback? onSettings;
  final bool isLoading;
  final String unavailableMessage;
  final Widget? body;
  final Widget bottomActions;
  final bool fieldManual;

  const WalletDetailScaffold({
    super.key,
    required this.walletName,
    required this.settingsTooltip,
    required this.onSettings,
    required this.isLoading,
    required this.unavailableMessage,
    required this.body,
    required this.bottomActions,
    this.fieldManual = false,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: fieldManual && !isLoading && body != null
        ? null
        : AppBar(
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
        padding: EdgeInsets.symmetric(
          horizontal: fieldManual ? walletDetailInset : 13,
          vertical: 16,
        ),
        child: bottomActions,
      ),
    ),
  );
}
