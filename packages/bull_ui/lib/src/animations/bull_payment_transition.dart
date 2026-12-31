import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../generated/l10n/bull_ui_localizations.dart';
import '../../generated/l10n/bull_ui_localizations_en.dart';
import '../data_display/bull_status_block.dart';
import '../theme/app_theme.dart' show AppTheme, AppThemeType;
import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import '../theme/payment_animation_palette.dart';
import 'bull_payment_animation.dart';
import 'bull_payment_progress.dart';
import 'bull_payment_step_rail.dart';
import 'payment_scenes.dart' show PaymentSceneText;
import 'scene_status.dart';

/// Payjoin tag of a Bitcoin payment: dim while the two wallets arrange it, lit
/// once it is ready.
enum BullPayjoinTag { arranging, ready }

/// One network a payment goes through, with its translated name.
typedef BullPaymentHop = ({BullPaymentNetwork network, String name});

/// Hosts the presentation of one payment attempt. Dismissing it only hides the
/// presentation; no callback starts, cancels, or settles a payment.
class BullPaymentTransition extends StatefulWidget {
  final BullPaymentNetwork network;
  final BullPaymentPhase phase;
  final BullPaymentDirection direction;
  final BullPaymentProgress? progress;

  /// Additional translated status, shown only when it adds to the headline.
  final String? statusTag;

  /// Shown beside the network chip while the payment uses Payjoin.
  final BullPayjoinTag? payjoin;

  /// Translated chip override in the form `NETWORK // DETAIL` (both parts nonempty).
  /// Only the network part is shown; otherwise the chip uses the default network descriptor.
  final String? descriptor;

  /// Translated title replacing the direction's own ("Send", "Receive"), for
  /// a flow with its own name such as an Exchange order.
  final String? title;
  final String status;

  /// An optional full-width page header using the resolved [title]. It moves
  /// the network badge into its own row above the scene. The returned header
  /// is rendered under the dark scene theme and owns its dismissal action.
  final PreferredSizeWidget Function(BuildContext context, String title)?
  headerBuilder;

  /// Owner-formatted, privacy-aware payment value and fiat equivalent.
  final Widget? amount;
  final String? fiat;

  /// Transaction Status captions share the dark scene's ink and status tones.
  /// Setup and other hosts keep their existing presentation.
  final bool useStatusCaption;

  /// Translated status of what follows the headline, shown under it: the
  /// refund of a failed payment, or the payout of an order whose headline tells
  /// the user's own part. It reads green once that is done too.
  final String? statusLine;

  /// The networks a swap goes through, source first, or the single one a
  /// payment ended up using.
  final List<BullPaymentHop> route;

  /// Optional localized information about the current observed status.
  final String? explanation;

  /// Owner supplied control shown after the status (for example retry).
  final Widget? bottom;

  /// Height the host's footer takes beyond its usual single action. The text
  /// area gives it up, so the scene keeps its size when an action comes or goes.
  final double extraFooterHeight;
  final VoidCallback? onBackdropTap;
  final VoidCallback? onBack;
  final VoidCallback onDone;

  const BullPaymentTransition({
    super.key,
    required this.network,
    required this.phase,
    this.direction = BullPaymentDirection.outgoing,
    this.progress,
    this.statusTag,
    this.payjoin,
    this.descriptor,
    this.title,
    this.headerBuilder,
    required this.status,
    this.amount,
    this.fiat,
    this.useStatusCaption = false,
    this.statusLine,
    this.route = const [],
    this.explanation,
    this.bottom,
    this.extraFooterHeight = 0,
    this.onBackdropTap,
    this.onBack,
    required this.onDone,
  }) : assert(
         headerBuilder == null || onBack == null,
         'A page header replaces the default onBack control',
       );

  @override
  State<BullPaymentTransition> createState() => _BullPaymentTransitionState();
}

class _BullPaymentTransitionState extends State<BullPaymentTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro;
  late final AppLifecycleListener _lifecycle;
  late final String _initialStatus;
  bool _canAdvance = false;
  bool _reduced = false;
  bool _visible = false;

  /// The status of a wallet setup until its success lands on the scene.
  String? _heldStatus;

  @override
  void initState() {
    super.initState();
    _initialStatus = widget.status;
    _intro = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..addStatusListener(_introStatus);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _updateIntro());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context);
    if (_reduced) _canAdvance = true;
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _updateIntro();
  }

  @override
  void didUpdateWidget(BullPaymentTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.phase != BullPaymentPhase.success) {
      _heldStatus = null;
    } else if (oldWidget.phase != BullPaymentPhase.success &&
        widget.network == BullPaymentNetwork.walletSetup &&
        !_reduced) {
      _heldStatus = oldWidget.status;
    }
  }

  void _releaseStatus() {
    if (_heldStatus != null) setState(() => _heldStatus = null);
  }

  void _updateIntro() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (widget.network.isSetup ||
        _reduced ||
        _canAdvance ||
        !_visible ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      _intro.stop();
    } else if (!_intro.isAnimating) {
      _intro.forward();
    }
  }

  void _introStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      setState(() => _canAdvance = true);
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _intro.dispose();
    super.dispose();
  }

  String _title(BullUiLocalizations l10n) {
    if (widget.network.isSetup) return l10n.setupHeader;
    final title = widget.title;
    if (title != null && title.isNotEmpty) return title;
    if (widget.network == BullPaymentNetwork.arkExit) {
      return l10n.paymentTitleExit;
    }
    return widget.direction == BullPaymentDirection.incoming
        ? l10n.paymentTitleReceive
        : l10n.paymentTitleSend;
  }

  String _chip(BullUiLocalizations l10n) {
    if (widget.network == BullPaymentNetwork.appSetup) {
      return l10n.setupStorageChip;
    }
    if (widget.network == BullPaymentNetwork.walletSetup) {
      return l10n.setupWalletChip;
    }
    final parts = widget.descriptor?.split('//');
    final override =
        parts != null &&
            parts.length == 2 &&
            parts.every((part) => part.trim().isNotEmpty)
        ? parts.first
        : null;
    final descriptor = PaymentSceneText.resolve(
      l10n,
      network: widget.network,
      phase: widget.phase,
      direction: widget.direction,
    ).descriptor;
    return (override ?? descriptor.split('//').first).trim().toUpperCase();
  }

  Color _networkColor(PaymentAnimationPalette p, BullPaymentNetwork network) =>
      switch (network) {
        BullPaymentNetwork.bitcoin => p.bitcoin,
        BullPaymentNetwork.lightning => p.lightning,
        BullPaymentNetwork.liquid => p.liquid,
        BullPaymentNetwork.ark || BullPaymentNetwork.arkExit => p.ark,
        BullPaymentNetwork.boltz => p.boltz,
        BullPaymentNetwork.exchange =>
          switch (widget.progress?.exchange?.wallet) {
            BullExchangeWallet.bitcoin => p.bitcoin,
            BullExchangeWallet.liquid => p.liquid,
            BullExchangeWallet.lightning => p.lightning,
            BullExchangeWallet.ark => p.ark,
            null => p.gray,
          },
        BullPaymentNetwork.appSetup || BullPaymentNetwork.walletSetup => p.gray,
      };

  Widget _badge(
    BuildContext context,
    PaymentAnimationPalette palette,
    String label,
    Color color, {
    bool dim = false,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      border: Border.all(
        color: dim ? palette.gray.withValues(alpha: .5) : palette.gray,
      ),
      borderRadius: BorderRadius.circular(context.bullShapes.chip),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: dim ? null : color,
            border: Border.all(color: color),
          ),
          child: const SizedBox.square(dimension: 6),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: context.bullType.caption.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 1.3,
              color: dim ? palette.gray : palette.foreground,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _route(BuildContext context, PaymentAnimationPalette palette) {
    final style = context.bullType.body.copyWith(
      fontWeight: FontWeight.w600,
      color: palette.foreground,
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: BullSpacing.xs,
      children: [
        for (final (i, hop) in widget.route.indexed) ...[
          if (i > 0) Icon(Icons.arrow_forward, size: 16, color: palette.gray),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: BullSpacing.xs,
            children: [
              ColoredBox(
                color: _networkColor(palette, hop.network),
                child: const SizedBox.square(dimension: 7),
              ),
              Text(hop.name, style: style),
            ],
          ),
        ],
      ],
    );
  }

  Widget _badges(
    BuildContext context,
    BullUiLocalizations l10n,
    PaymentAnimationPalette palette, {
    required double width,
  }) {
    final network = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width * .42),
      child: _badge(
        context,
        palette,
        _chip(l10n),
        _networkColor(palette, widget.network),
      ),
    );
    final payjoin = widget.payjoin;
    if (payjoin == null) return network;
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 4,
      runSpacing: 4,
      children: [
        _badge(
          context,
          palette,
          l10n.paymentTagPayjoin.toUpperCase(),
          palette.payjoin,
          dim: payjoin == BullPayjoinTag.arranging,
        ),
        network,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.useStatusCaption) return _buildScene(context);
    final theme = AppTheme.themeData(AppThemeType.dark);
    final palette = Theme.of(context).extension<PaymentAnimationPalette>();
    return Theme(
      data: palette == null
          ? theme
          : theme.copyWith(extensions: [...theme.extensions.values, palette]),
      child: Builder(builder: _buildScene),
    );
  }

  Widget _buildScene(BuildContext context) {
    final l10n =
        Localizations.of<BullUiLocalizations>(context, BullUiLocalizations) ??
        BullUiLocalizationsEn();
    final setup = widget.network.isSetup;
    final showIntro = !setup && !_reduced && !_canAdvance;
    final phase = showIntro ? BullPaymentPhase.initiated : widget.phase;
    // The intro of a payment still on its way already tells the truth.
    final masked = showIntro && widget.phase != BullPaymentPhase.sending;
    final palette =
        Theme.of(context).extension<PaymentAnimationPalette>() ??
        PaymentAnimationPalette.standard;
    final successful =
        (phase == BullPaymentPhase.success && _heldStatus == null) ||
        (!showIntro &&
            widget.statusLine != null &&
            widget.progress?.isPaidIn == true);
    final headline = masked ? _initialStatus : _heldStatus ?? widget.status;
    final failed =
        phase == BullPaymentPhase.failed ||
        (!showIntro && widget.progress?.refund != null);
    final tag = widget.statusTag;
    final explanation = widget.explanation;
    final subtitles = {
      if (!masked && tag != null && tag.isNotEmpty && tag != headline) tag,
      if (!masked &&
          explanation != null &&
          explanation != headline &&
          explanation != widget.status)
        explanation,
    };
    final amount = masked ? null : widget.amount;
    final fiat = amount != null ? widget.fiat : null;
    final back = widget.onBack ?? widget.onBackdropTap;
    final type = context.bullType;
    final headlineColor = widget.useStatusCaption
        ? successful
              ? BullStatusTone.success.textColor(context)
              : failed
              ? BullStatusTone.error.textColor(context)
              : context.bull.text
        : successful
        ? palette.success
        : failed
        ? palette.failure
        : palette.foreground;
    return Listener(
      behavior: HitTestBehavior.opaque,
      child: Material(
        color: palette.background,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.onBackdropTap case final onBackdropTap?)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: onBackdropTap,
              ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Match the 336 × 696 reference at its native size. Only
                  // the illustration scales; text and controls stay native.
                  final width = math.min(constraints.maxWidth, 420.0);
                  final height = constraints.maxHeight;
                  final textSize = type.display.fontSize;
                  final textScale = textSize == null || textSize <= 0
                      ? 1.0
                      : MediaQuery.textScalerOf(context).scale(textSize) /
                            textSize;
                  // Give the caption and owner controls more room as text grows.
                  final sceneHeight = math.min(
                    width * (300 / 336),
                    (height + widget.extraFooterHeight) *
                        .44 /
                        math.max(1.0, textScale),
                  );
                  final top = math.min(40.0, height * .06);
                  final inset = math.min(22.0, width * .07);
                  final headerBuilder = widget.headerBuilder;
                  final badge = _badges(context, l10n, palette, width: width);
                  final scene = Center(
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: Column(
                        children: [
                          if (headerBuilder != null)
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: inset,
                                ),
                                child: badge,
                              ),
                            )
                          else ...[
                            SizedBox(height: top),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: inset),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Row(
                                  children: [
                                    if (back != null)
                                      SizedBox.square(
                                        dimension: 48,
                                        child: BackButton(
                                          color: palette.foreground,
                                          onPressed: back,
                                        ),
                                      ),
                                    Expanded(
                                      child: Semantics(
                                        header: true,
                                        child: Text(
                                          _title(l10n),
                                          style: type.subtitle.copyWith(
                                            color: palette.foreground,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    badge,
                                  ],
                                ),
                              ),
                            ),
                          ],
                          SizedBox(
                            height: sceneHeight,
                            width: width,
                            child: BullPaymentAnimation(
                              network: widget.network,
                              phase: phase,
                              direction: widget.direction,
                              progress: widget.progress,
                              statusTag: widget.statusTag,
                              descriptor: widget.descriptor,
                              framed: true,
                              onImpact: () {
                                unawaited(HapticFeedback.mediumImpact());
                                _releaseStatus();
                              },
                              onDone: () {
                                _releaseStatus();
                                widget.onDone();
                              },
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              hitTestBehavior: HitTestBehavior.deferToChild,
                              padding: EdgeInsets.fromLTRB(
                                inset,
                                14,
                                inset,
                                24,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (widget.progress case final progress?) ...[
                                    BullPaymentStepRail(
                                      progress: progress,
                                      network: widget.network,
                                      phase: phase,
                                      palette: palette,
                                      reduced: _reduced || !_visible,
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  SceneStatus(
                                    headline,
                                    color: headlineColor,
                                    header: widget.useStatusCaption,
                                  ),
                                  if (!masked)
                                    if (widget.statusLine case final line?)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: BullSpacing.xxs,
                                        ),
                                        child: Semantics(
                                          liveRegion: true,
                                          child: Text(
                                            line,
                                            style: type.subtitle.copyWith(
                                              color:
                                                  phase ==
                                                          BullPaymentPhase
                                                              .success ||
                                                      widget.progress?.refund ==
                                                          BullPaymentRefund.done
                                                  ? palette.success
                                                  : palette.foreground,
                                            ),
                                          ),
                                        ),
                                      ),
                                  if (widget.route.isNotEmpty)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        top: widget.statusLine == null
                                            ? BullSpacing.xxs
                                            : BullSpacing.sm,
                                      ),
                                      child: _route(context, palette),
                                    ),
                                  if (amount != null)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        top:
                                            widget.statusLine == null ||
                                                widget.route.isNotEmpty
                                            ? 4
                                            : BullSpacing.sm,
                                      ),
                                      child: DefaultTextStyle(
                                        style: type.headline.copyWith(
                                          color: palette.foreground,
                                        ),
                                        child: amount,
                                      ),
                                    ),
                                  if (fiat != null)
                                    Text(
                                      fiat,
                                      style: type.caption.copyWith(
                                        color: palette.foreground,
                                      ),
                                    ),
                                  for (final subtitle in subtitles)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        subtitle,
                                        style: type.body.copyWith(
                                          color: palette.foreground,
                                        ),
                                      ),
                                    ),
                                  if (widget.bottom case final bottom?)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 16),
                                      child: Align(
                                        alignment: Alignment.centerLeft,
                                        child: bottom,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                  if (headerBuilder == null) return scene;
                  final header = headerBuilder(context, _title(l10n));
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: header.preferredSize.height,
                        child: Theme(
                          data: AppTheme.themeData(AppThemeType.dark),
                          child: header,
                        ),
                      ),
                      Expanded(child: scene),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
