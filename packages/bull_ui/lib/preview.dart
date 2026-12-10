/// Frozen frames of the `bull_ui` animations, for catalogues and tests only.
///
/// Never use these widgets in a production screen: the real widgets
/// ([BullPaymentTransition], [BullRecoverBullVault], [BullRecoverBullConnection])
/// own the ticker, the sensors, the haptics and the callbacks. A preview paints
/// one instant with the production painters and nothing else: no ticker, no
/// sensor, no haptic feedback and no callback. The same inputs always give the
/// same frame, so a developer reworking a scene can freeze any instant, scrub
/// back and forth, and compare states side by side.
library;

import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'bull_ui.dart';
import 'generated/l10n/bull_ui_localizations_en.dart';
import 'src/animations/payment_scenes.dart'
    show
        PaymentSceneText,
        PaymentScenes,
        paintRecoverBullConnection,
        paintRecoverBullVault;
import 'src/animations/recoverbull/vault_timeline.dart';

PaymentAnimationPalette _palette(BuildContext context) =>
    Theme.of(context).extension<PaymentAnimationPalette>() ??
    PaymentAnimationPalette.standard;

/// One frozen frame of a payment scene (any [BullPaymentNetwork], including
/// Ark, onboarding and Exchange).
///
/// Paints what [BullPaymentAnimation] paints at [elapsed] seconds into
/// [phase], with the step state of [progress]. Roll and spring roll are 0.
class BullPaymentScenePreview extends StatelessWidget {
  final BullPaymentNetwork network;
  final BullPaymentPhase phase;

  /// Seconds since the phase began. Also drives the looping details.
  final double elapsed;
  final BullPaymentDirection direction;

  /// Steps, failure, refund, setup and exchange details, as given to the real
  /// widget. Null draws the decorative default.
  final BullPaymentProgress? progress;

  /// The setup state the scene transitions from, when [progress] carries a
  /// setup.
  final BullSetupScene? previousSetup;

  /// Draw only the illustration frame, as [BullPaymentTransition] does.
  final bool framed;

  /// The still pose used under reduced motion (settled, no looping detail).
  final bool reduced;

  /// Seconds since a direct on-chain broadcast was observed, if it was.
  final double? sentElapsed;

  /// The Exchange mark, when the preview should draw it. Null is fine.
  final ui.Image? exchangeMark;

  const BullPaymentScenePreview({
    super.key,
    required this.network,
    required this.phase,
    this.elapsed = 0,
    this.direction = BullPaymentDirection.outgoing,
    this.progress,
    this.previousSetup,
    this.framed = true,
    this.reduced = false,
    this.sentElapsed,
    this.exchangeMark,
  });

  @override
  Widget build(BuildContext context) {
    final l10n =
        Localizations.of<BullUiLocalizations>(context, BullUiLocalizations) ??
        BullUiLocalizationsEn();
    final text = PaymentSceneText.resolve(
      l10n,
      network: network,
      phase: phase,
      direction: direction,
      steps: progress?.steps ?? const [],
      exchange: progress?.exchange,
    );
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: framed ? 336 / 302 : 336 / 696,
        child: CustomPaint(
          painter: _PaymentPreviewPainter(
            preview: this,
            text: PaymentSceneText(steps: text.steps, ends: text.ends),
            palette: _palette(context),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _PaymentPreviewPainter extends CustomPainter {
  final BullPaymentScenePreview preview;
  final PaymentSceneText text;
  final PaymentAnimationPalette palette;

  const _PaymentPreviewPainter({
    required this.preview,
    required this.text,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final progress = preview.progress;
    final reduced = preview.reduced;
    final phase = preview.phase;
    // The same still pose as BullPaymentAnimation: reduced motion, or a setup
    // that failed or has played its short success finale.
    final settled =
        reduced ||
        preview.network.isSetup &&
            (phase == BullPaymentPhase.failed ||
                phase == BullPaymentPhase.success && preview.elapsed >= .9);
    PaymentScenes().paint(
      canvas,
      size,
      network: preview.network,
      phase: phase,
      elapsed: settled ? 3 : preview.elapsed,
      time: settled ? 0 : preview.elapsed,
      roll: 0,
      springRoll: 0,
      palette: palette,
      direction: preview.direction,
      stepCount: progress?.total ?? 0,
      completed: progress?.completed ?? 0,
      failedAt: progress?.failedAt,
      skippedAt: progress?.skippedAt,
      refund: progress?.refund,
      currentState: progress?.currentState ?? BullPaymentStepState.active,
      currentFraction: progress?.currentFraction,
      setup: progress?.setup,
      previousSetup: preview.previousSetup,
      exchange: progress?.exchange,
      exchangeMark: preview.exchangeMark,
      text: text,
      reduced: reduced,
      framed: preview.framed,
      sentElapsed: preview.sentElapsed,
    );
  }

  @override
  bool shouldRepaint(_PaymentPreviewPainter old) =>
      old.palette != palette ||
      old.text.steps != text.steps ||
      old.text.ends != text.ends ||
      old.preview.network != preview.network ||
      old.preview.phase != preview.phase ||
      old.preview.elapsed != preview.elapsed ||
      old.preview.direction != preview.direction ||
      old.preview.progress != preview.progress ||
      old.preview.previousSetup != preview.previousSetup ||
      old.preview.framed != preview.framed ||
      old.preview.reduced != preview.reduced ||
      old.preview.sentElapsed != preview.sentElapsed ||
      old.preview.exchangeMark != preview.exchangeMark;
}

/// What happens at an instant listed by
/// [BullRecoverBullVaultPreview.keyInstants].
enum BullVaultInstantKind {
  /// The playhead enters a step of the flow.
  stepStart,

  /// The playhead stops on a confirmation the owner has not given.
  held,

  /// The terminal pose (success, opened or failure) is reached.
  terminal,

  /// The terminal pose has settled: nothing moves but the looping details.
  settled,
}

/// An instant worth showing in a storyboard of the vault scene.
typedef BullVaultInstant = ({
  /// Real seconds since the scene appeared: the `at` of the preview.
  double at,

  /// Index of the step shown at that instant, from 0 to the flow's step count
  /// minus 1.
  int step,
  BullVaultInstantKind kind,
});

/// One frozen frame of the RecoverBull vault scene, at [at] seconds of real
/// time since the scene appeared.
///
/// The frame is the one [BullRecoverBullVault] paints at that time when
/// [progress] and [failure] never change: the timeline is replayed from zero in
/// fixed steps of 1/60 s, so any [at] can be reached in any order. It draws
/// the scene only, not the progress bar or the captions.
class BullRecoverBullVaultPreview extends StatelessWidget {
  static const _step = 1 / 60;

  final BullVaultFlow flow;
  final BullVaultProgress progress;
  final BullVaultFailure? failure;

  /// Seconds of real time since the scene appeared.
  final double at;

  /// One label per step, as for the real widget (6 or 3).
  final List<String> steps;

  /// As [BullRecoverBullVault.resume].
  final bool resume;

  /// The still pose used under reduced motion; [at] is ignored.
  final bool reduced;

  const BullRecoverBullVaultPreview({
    super.key,
    required this.flow,
    required this.steps,
    this.progress = BullVaultProgress.working,
    this.failure,
    this.at = 0,
    this.resume = false,
    this.reduced = false,
  });

  /// The instants of [flow] that tell its story, derived from the timeline
  /// itself: each step start, the gate the playhead waits at, the terminal
  /// pose and its settling. Sorted by time; the first is always the first step
  /// at 0.
  ///
  /// The instants depend on [progress] and [failure] exactly as the real scene
  /// does: with `working` the list ends at the gate the playhead waits on.
  static List<BullVaultInstant> keyInstants(
    BullVaultFlow flow, {
    BullVaultProgress progress = BullVaultProgress.working,
    BullVaultFailure? failure,
    bool resume = false,
  }) {
    final timeline = VaultTimeline(flow, resume: resume);
    final instants = <BullVaultInstant>[
      (at: 0, step: timeline.step, kind: BullVaultInstantKind.stepStart),
    ];
    var step = timeline.step;
    var held = false;
    var terminal = false;
    // The longest authored flow plays for about 11 s; the bound only guards a
    // timeline that never ends.
    for (var i = 1; i <= 60 * 30; i++) {
      timeline.advance(_step, progress, failure);
      final at = i * _step;
      if (timeline.terminal == VaultTerminal.none) {
        if (timeline.step != step) {
          step = timeline.step;
          instants.add((
            at: at,
            step: step,
            kind: BullVaultInstantKind.stepStart,
          ));
        }
        if (timeline.held && !held) {
          instants.add((at: at, step: step, kind: BullVaultInstantKind.held));
        }
        held = timeline.held;
        if (held) break;
        continue;
      }
      if (!terminal) {
        terminal = true;
        instants.add((
          at: at,
          step: timeline.step,
          kind: BullVaultInstantKind.terminal,
        ));
      }
      if (timeline.settled) {
        instants.add((
          at: at,
          step: timeline.step,
          kind: BullVaultInstantKind.settled,
        ));
        break;
      }
    }
    return instants;
  }

  VaultTimeline _timeline() {
    final timeline = VaultTimeline(flow, resume: resume);
    if (reduced) return timeline..settle(progress, failure);
    final whole = (at * 60 + 1e-6).floor();
    for (var i = 0; i < whole; i++) {
      timeline.advance(_step, progress, failure);
    }
    final rest = at - whole * _step;
    if (rest > 1e-9) timeline.advance(rest, progress, failure);
    return timeline;
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: 336 / 302,
        child: CustomPaint(
          painter: _VaultPreviewPainter(
            preview: this,
            scene: _timeline().scene,
            palette: _palette(context),
          ),
        ),
      ),
    );
  }
}

class _VaultPreviewPainter extends CustomPainter {
  final BullRecoverBullVaultPreview preview;
  final VaultScene scene;
  final PaymentAnimationPalette palette;

  const _VaultPreviewPainter({
    required this.preview,
    required this.scene,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) => paintRecoverBullVault(
    canvas,
    size,
    scene: scene,
    steps: preview.steps,
    still: preview.reduced,
    palette: palette,
  );

  @override
  bool shouldRepaint(_VaultPreviewPainter old) =>
      old.palette != palette ||
      old.preview.reduced != preview.reduced ||
      old.preview.steps != preview.steps ||
      old.preview.flow != preview.flow ||
      old.preview.progress != preview.progress ||
      old.preview.failure != preview.failure ||
      old.preview.at != preview.at ||
      old.preview.resume != preview.resume;
}

/// One frozen frame of the RecoverBull Tor connection scene.
///
/// [search] and [terminal] are the seconds of the looping search animation and
/// of the connected finale (up to 2.35 s); they only matter for the poses that
/// use them. It draws the scene only, not the step segments or the texts.
class BullRecoverBullConnectionPreview extends StatelessWidget {
  final BullConnectionPose pose;
  final BullConnectionRoute route;
  final List<BullConnectionStep> steps;
  final bool filterPlate;
  final double search;
  final double terminal;

  /// The still pose used under reduced motion.
  final bool still;

  const BullRecoverBullConnectionPreview({
    super.key,
    required this.pose,
    required this.route,
    this.steps = const [],
    this.filterPlate = false,
    this.search = 0,
    this.terminal = 0,
    this.still = false,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AspectRatio(
        aspectRatio: 336 / 302,
        child: CustomPaint(
          painter: _ConnectionPreviewPainter(
            preview: this,
            palette: _palette(context),
          ),
        ),
      ),
    );
  }
}

class _ConnectionPreviewPainter extends CustomPainter {
  final BullRecoverBullConnectionPreview preview;
  final PaymentAnimationPalette palette;

  const _ConnectionPreviewPainter({
    required this.preview,
    required this.palette,
  });

  @override
  void paint(Canvas canvas, Size size) => paintRecoverBullConnection(
    canvas,
    size,
    pose: preview.pose,
    route: preview.route,
    steps: preview.steps,
    filterPlate: preview.filterPlate,
    still: preview.still,
    search: preview.search,
    terminal: preview.terminal,
    palette: palette,
  );

  @override
  bool shouldRepaint(_ConnectionPreviewPainter old) =>
      old.palette != palette ||
      old.preview.pose != preview.pose ||
      old.preview.route != preview.route ||
      old.preview.filterPlate != preview.filterPlate ||
      old.preview.search != preview.search ||
      old.preview.terminal != preview.terminal ||
      old.preview.still != preview.still ||
      old.preview.steps.length != preview.steps.length ||
      Iterable<int>.generate(preview.steps.length)
          .any((i) => old.preview.steps[i] != preview.steps[i]);
}
