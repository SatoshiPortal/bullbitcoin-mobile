import 'dart:ui' show SemanticsRole;

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;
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
    resizeToAvoidBottomInset: false,
    body: WalletDetailChrome(
      tone: tone,
      title: walletName,
      settingsTooltip: settingsTooltip,
      onSettings: onSettings,
      onBack: () => Navigator.maybePop(context),
      hasHero: !isLoading && body != null,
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

class _WalletDetailTopInset extends InheritedWidget {
  final double topInset;

  const _WalletDetailTopInset({required this.topInset, required super.child});

  static double maybeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_WalletDetailTopInset>()
          ?.topInset ??
      0;

  @override
  bool updateShouldNotify(_WalletDetailTopInset oldWidget) =>
      oldWidget.topInset != topInset;
}

/// The toolbar owns the system inset and floats transparently over the
/// continuous [WalletDetailHero] pattern at rest, fading in a scrim on scroll.
class WalletDetailChrome extends StatefulWidget {
  final BullPatternTone tone;
  final String title;
  final String settingsTooltip;
  final VoidCallback onBack;
  final VoidCallback? onSettings;
  final bool hasHero;
  final Widget child;

  const WalletDetailChrome({
    super.key,
    required this.tone,
    required this.title,
    required this.settingsTooltip,
    required this.onBack,
    required this.onSettings,
    this.hasHero = true,
    required this.child,
  });

  @override
  State<WalletDetailChrome> createState() => _WalletDetailChromeState();
}

class _WalletDetailChromeState extends State<WalletDetailChrome> {
  static const double _topBarContentHeight = BullSizes.touchTarget + 8;

  final ValueNotifier<double> _barScrimOpacity = ValueNotifier<double>(0);

  @override
  void didUpdateWidget(WalletDetailChrome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasHero != widget.hasHero) {
      _barScrimOpacity.value = 0;
    }
  }

  @override
  void dispose() {
    _barScrimOpacity.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    if (!widget.hasHero ||
        notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final next = (notification.metrics.pixels / 48).clamp(0.0, 1.0);
    if ((next - _barScrimOpacity.value).abs() > 0.01) {
      _barScrimOpacity.value = next;
    }
    return false;
  }

  Widget _buildTopBar(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.bull;
    return Theme(
      data: theme.copyWith(
        extensions: [
          ...theme.extensions.values.where((value) => value is! BullTheme),
          colors.copyWith(text: colors.onPrimary),
        ],
      ),
      child: BullTopBar(
        title: widget.title,
        titleWidget: widget.title.isEmpty
            ? const BullShimmerLine(width: 150)
            : null,
        onBack: widget.onBack,
        onAction: widget.onSettings,
        actionIcon: BullIcons.settings,
        actionTooltip: widget.settingsTooltip,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top + _topBarContentHeight;
    final scrimColor = context.bull.onSurfaceFixed;

    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            sortKey: const OrdinalSortKey(1),
            child: Padding(
              padding: EdgeInsets.only(top: widget.hasHero ? 0 : topInset),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: _WalletDetailTopInset(
                  topInset: widget.hasHero ? topInset : 0,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: widget.child,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Semantics(
            sortKey: const OrdinalSortKey(0),
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: const SystemUiOverlayStyle(
                statusBarBrightness: Brightness.dark,
                statusBarIconBrightness: Brightness.light,
              ),
              child: widget.hasHero
                  ? ValueListenableBuilder<double>(
                      valueListenable: _barScrimOpacity,
                      builder: (context, opacity, bar) => ColoredBox(
                        color: opacity == 0
                            ? Colors.transparent
                            : scrimColor.withValues(alpha: 0.92 * opacity),
                        child: bar,
                      ),
                      child: _buildTopBar(context),
                    )
                  : _WalletDetailPattern(
                      tone: widget.tone,
                      pinned: true,
                      child: _buildTopBar(context),
                    ),
            ),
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
  Widget build(BuildContext context) {
    final topInset = _WalletDetailTopInset.maybeOf(context);
    return _WalletDetailPattern(
      tone: tone,
      pinned: false,
      child: Padding(
        padding: EdgeInsets.only(top: topInset),
        child: child,
      ),
    );
  }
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
