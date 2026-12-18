import 'dart:ui' show SemanticsRole;

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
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
  final BullPatternTone tone;

  const WalletDetailScaffold({
    super.key,
    required this.walletName,
    required this.settingsTooltip,
    required this.onSettings,
    required this.isLoading,
    required this.unavailableMessage,
    required this.body,
    required this.bottomActions,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    body: WalletDetailChrome(
      tone: tone,
      title: walletName,
      settingsTooltip: settingsTooltip,
      onSettings: onSettings,
      onBack: () => Navigator.maybePop(context),
      child: isLoading
          ? Semantics(
              container: true,
              liveRegion: true,
              role: SemanticsRole.loadingSpinner,
              child: const Align(
                alignment: Alignment.topCenter,
                child: BullShimmerBox(height: 100),
              ),
            )
          : body ??
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      unavailableMessage,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: walletDetailInset,
          vertical: 16,
        ),
        child: bottomActions,
      ),
    ),
  );
}

/// The toolbar owns the system inset and sits outside the scroll viewport.
class WalletDetailChrome extends StatelessWidget {
  final BullPatternTone tone;
  final String title;
  final String settingsTooltip;
  final VoidCallback onBack;
  final VoidCallback? onSettings;
  final Widget child;

  const WalletDetailChrome({
    super.key,
    required this.tone,
    required this.title,
    required this.settingsTooltip,
    required this.onBack,
    required this.onSettings,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.bull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarBrightness: Brightness.dark,
            statusBarIconBrightness: Brightness.light,
          ),
          child: _WalletDetailPattern(
            tone: tone,
            pinned: true,
            child: SafeArea(
              bottom: false,
              child: Theme(
                data: theme.copyWith(
                  extensions: [
                    ...theme.extensions.values.where(
                      (value) => value is! BullTheme,
                    ),
                    colors.copyWith(text: colors.onPrimary),
                  ],
                ),
                child: BullTopBar(
                  title: title,
                  titleWidget: title.isEmpty
                      ? const BullShimmerLine(width: 150)
                      : null,
                  onBack: onBack,
                  onAction: onSettings,
                  actionIcon: BullIcons.settings,
                  actionTooltip: settingsTooltip,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: child,
          ),
        ),
      ],
    );
  }
}

/// The patterned part of the hero that scrolls separately from the toolbar.
class WalletDetailHero extends StatelessWidget {
  final BullPatternTone tone;
  final Widget child;

  const WalletDetailHero({super.key, required this.tone, required this.child});

  @override
  Widget build(BuildContext context) =>
      _WalletDetailPattern(tone: tone, pinned: false, child: child);
}

class _WalletDetailPattern extends StatelessWidget {
  final BullPatternTone tone;
  final bool pinned;
  final Widget child;

  const _WalletDetailPattern({
    required this.tone,
    required this.pinned,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final ink = context.bull.onSurfaceFixed;
    final (top, middle, bottom) = switch (tone) {
      BullPatternTone.ark || BullPatternTone.arkBlue => (.85, .45, .10),
      BullPatternTone.instant => (.92, .55, .12),
      _ => (.92, .55, .15),
    };
    final pattern = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: pinned ? ink.withValues(alpha: top) : null,
        gradient: pinned
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .6, 1],
                colors: [
                  for (final alpha in [top, middle, bottom])
                    ink.withValues(alpha: alpha),
                ],
              ),
      ),
      child: BullPatternBackground(tone: tone, scrim: BullPatternScrim.none),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: pinned
              ? pattern
              : BullPullableBody.stationaryBackdrop(child: pattern),
        ),
        child,
      ],
    );
  }
}
