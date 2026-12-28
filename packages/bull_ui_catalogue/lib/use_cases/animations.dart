// Animation workshop: every bull_ui animation, without a backend.
//
// The `[Animations]` folders mirror `packages/bull_ui/lib/src/animations/`.
// Each family has two use cases that share the same state knobs.
//
// - Live: with `auto replay` (on by default), the real public widget plays a
//   whole run from its start to the chosen outcome, then starts over. With it
//   off, one frozen instant of any state, painted by the production painters
//   through `package:bull_ui/preview.dart`; move the time slider to scrub.
// - Storyboard: a grid of frozen key frames with their time and step.
//
// Callbacks are no-ops and every label is a made-up English fixture.

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/preview.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart' as m;
import 'package:widgetbook/widgetbook.dart';
import 'package:widgetbook_annotation/widgetbook_annotation.dart' as widgetbook;

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

String _name(Object? value) => value == null ? 'none' : (value as Enum).name;

/// Wraps [child] in a MediaQuery that asks for reduced motion when [reduced].
m.Widget _motion(m.BuildContext context, bool reduced, m.Widget child) =>
    reduced
    ? m.MediaQuery(
        data: m.MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child,
      )
    : child;

T _pick<T extends Object?>(
  m.BuildContext context,
  String label,
  List<T> options, {
  T? initial,
}) => context.knobs.object.dropdown<T>(
  label: label,
  options: options,
  initialOption: initial,
  labelBuilder: _name,
);

/// Like [_pick], with a leading `none` that gives null. Widgetbook's dropdown
/// cannot hold a null option, so the knob lists names.
T? _pickOrNone<T extends Enum>(
  m.BuildContext context,
  String label,
  List<T> values,
) {
  final name = context.knobs.object.dropdown<String>(
    label: label,
    options: ['none', ...values.map((v) => v.name)],
  );
  return values.where((v) => v.name == name).firstOrNull;
}

/// Reads a knob that counts from 0 to [max].
int _count(m.BuildContext context, String label, int max, int initial) =>
    context.knobs.int.slider(
      label: label,
      initialValue: initial.clamp(0, max),
      min: 0,
      max: max,
    );

/// How a live run ends.
enum AnimationOutcome { success, fail }

/// The state to show from [at] seconds into a run.
typedef AnimationBeat<T> = ({double at, T state});

/// A run from the start: its beats in time order, and when it starts over.
typedef AnimationScript<T> = ({List<AnimationBeat<T>> beats, double length});

/// The state of [script] at [time] seconds.
T animationStateAt<T>(AnimationScript<T> script, double time) =>
    script.beats.lastWhere((b) => b.at <= time).state;

/// Knobs every live use case reads first: auto replay and reduced motion.
({bool auto, bool reduced}) _liveKnobs(m.BuildContext context) => (
  auto: context.knobs.boolean(label: 'auto replay', initialValue: true),
  reduced: context.knobs.boolean(label: 'reduced motion'),
);

AnimationOutcome _outcomeKnob(m.BuildContext context) =>
    _pick(context, 'outcome', AnimationOutcome.values);

double _pauseKnob(m.BuildContext context) => context.knobs.double.slider(
  label: 'pause between loops (s)',
  initialValue: 2,
  min: 0,
  max: 10,
  divisions: 20,
);

/// Reads a time knob in seconds, shown while auto replay is off.
double _time(
  m.BuildContext context,
  String label, {
  required double initial,
  required double max,
}) => context.knobs.double.slider(
  label: label,
  initialValue: initial,
  min: 0,
  max: max,
  divisions: (max * 20).round(),
);

/// Plays [script] from its start and starts over at its end, handing the
/// state of each beat to [builder]. The builder key changes every loop so the
/// animation restarts. Give the loop a key that changes with the script.
class AnimationLoop<T> extends m.StatefulWidget {
  final AnimationScript<T> script;
  final m.Widget Function(m.Key key, T state) builder;

  const AnimationLoop({super.key, required this.script, required this.builder});

  @override
  m.State<AnimationLoop<T>> createState() => _AnimationLoopState<T>();
}

class _AnimationLoopState<T> extends m.State<AnimationLoop<T>>
    with m.SingleTickerProviderStateMixin {
  /// The longest step one frame may take, as the bull_ui animations do, so a
  /// slow or throttled page keeps the loop in step with the scene.
  static const _maxFrame = .25;

  late final Ticker _ticker;
  Duration? _last;
  double _time = 0;
  int _cycle = 0;
  int _beat = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick)..start();
  }

  void _tick(Duration now) {
    final script = widget.script;
    final delta = (now - (_last ?? now)).inMicroseconds / 1e6;
    _last = now;
    _time += delta < _maxFrame ? delta : _maxFrame;
    final time = _time;
    if (time >= script.length) {
      _time = 0;
      setState(() {
        _cycle++;
        _beat = 0;
      });
      return;
    }
    final beat = script.beats.lastIndexWhere((b) => b.at <= time);
    if (beat != _beat) setState(() => _beat = beat);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  m.Widget build(m.BuildContext context) => widget.builder(
    m.ValueKey(_cycle),
    widget.script.beats[_beat.clamp(0, widget.script.beats.length - 1)].state,
  );
}

/// A caption under a frame, in the active theme.
class AnimationStoryCard extends m.StatelessWidget {
  static const width = 220.0;

  final m.Widget frame;
  final String caption;

  const AnimationStoryCard({
    super.key,
    required this.frame,
    required this.caption,
  });

  @override
  m.Widget build(m.BuildContext context) {
    return m.SizedBox(
      width: width,
      child: m.Column(
        crossAxisAlignment: m.CrossAxisAlignment.start,
        children: [
          m.ClipRRect(
            borderRadius: m.BorderRadius.circular(context.bullShapes.card),
            child: frame,
          ),
          const m.SizedBox(height: 4),
          m.Text(
            caption,
            style: context.bullType.caption.copyWith(color: context.bull.text),
          ),
        ],
      ),
    );
  }
}

/// A scrollable grid of [cards] on the active surface.
class AnimationStoryboard extends m.StatelessWidget {
  final List<AnimationStoryCard> cards;

  const AnimationStoryboard({super.key, required this.cards});

  @override
  m.Widget build(m.BuildContext context) {
    return m.ColoredBox(
      color: context.bull.surface,
      child: m.SingleChildScrollView(
        padding: const m.EdgeInsets.all(16),
        child: m.SizedBox(
          width: double.infinity,
          child: m.Wrap(spacing: 16, runSpacing: 16, children: cards),
        ),
      ),
    );
  }
}

m.Widget _liveFrame(m.BuildContext context, m.Widget child) => m.ColoredBox(
  color: context.bull.surface,
  child: m.Center(child: child),
);

// ---------------------------------------------------------------------------
// Payment scenes: payment, ark, onboarding, exchange
// ---------------------------------------------------------------------------

/// The made-up steps each network shows.
List<String> animationStepLabels(BullPaymentNetwork network) =>
    switch (network) {
      BullPaymentNetwork.bitcoin => const [
        'Transaction prepared',
        'Transaction signed',
        'Broadcast to the network',
        'Confirmed in a block',
      ],
      BullPaymentNetwork.lightning => const [
        'Sending lockup',
        'Lockup sent',
        'Invoice paid',
        'Completed',
      ],
      BullPaymentNetwork.liquid => const [
        'Transaction prepared',
        'Outputs blinded',
        'Broadcast to the network',
        'Confirmed in a block',
      ],
      BullPaymentNetwork.boltz => const [
        'Sending lockup',
        'Lockup sent',
        'Claimable',
        'Claim broadcast',
        'Confirmed',
      ],
      BullPaymentNetwork.ark => const [
        'Round joined',
        'Coins signed',
        'Round finalized',
      ],
      BullPaymentNetwork.arkExit => const [
        'Exit started',
        'Timelock running',
        'Claimable',
        'Claimed',
      ],
      BullPaymentNetwork.exchange => const [
        'Order placed',
        'Payment received',
        'Order processing',
        'Payout sent',
      ],
      BullPaymentNetwork.appSetup => const [
        'Migration',
        'Database',
        'Wallet inventory',
        'Finalizing',
      ],
      BullPaymentNetwork.walletSetup => const [
        'Creating accounts',
        'Resolving secret',
        'Backing up',
      ],
    };

/// Everything the payment knobs decide.
typedef AnimationPaymentState = ({
  BullPaymentNetwork network,
  BullPaymentPhase phase,
  BullPaymentDirection direction,
  BullPaymentProgress progress,
});

/// The progress of [network] in [phase].
///
/// A phase fixes what the owner would report: nothing done when initiated,
/// everything done on success. [completed], [failedAt] and the rest only
/// apply to the phases where they make sense.
BullPaymentProgress animationProgress(
  BullPaymentNetwork network,
  BullPaymentPhase phase, {
  int completed = 1,
  int? failedAt,
  int? skippedAt,
  BullPaymentStepState state = BullPaymentStepState.active,
  BullPaymentRefund? refund,
  BullSwapRoute swapRoute = BullSwapRoute.bitcoinToLiquid,
  double? fraction,
  bool setupFault = false,
  BullExchangeKind exchangeKind = BullExchangeKind.buy,
  BullExchangeWallet exchangeWallet = BullExchangeWallet.bitcoin,
  BullSetupSecretState secret = BullSetupSecretState.resolved,
  BullSetupBackupState backup = BullSetupBackupState.active,
}) {
  final labels = animationStepLabels(network);
  final total = labels.length;
  final done = switch (phase) {
    BullPaymentPhase.initiated => 0,
    BullPaymentPhase.success => total,
    _ => completed.clamp(0, total),
  };
  final failed = phase == BullPaymentPhase.failed
      ? (failedAt ?? done.clamp(0, total - 1))
      : null;
  // A refund replaces the statuses the payment never reached.
  final refunding = failed != null && refund != null;
  final steps = refunding
      ? [...labels.take(failed), 'Failed', 'Refund in progress', 'Refunded']
      : labels;
  final fault = setupFault || phase == BullPaymentPhase.failed;
  BullSetupScene? setup;
  if (network == BullPaymentNetwork.appSetup) {
    // Sample the database step halfway through a twelve-stone arch.
    // Only inventory and finalization draw inner arcs in the startup view.
    const owners = 12;
    final step = (failed ?? done).clamp(0, total - 1);
    final admitted = switch (step) {
      0 => 0,
      1 => owners ~/ 2,
      _ => owners,
    };
    setup = BullAppSetupScene(
      owners: [
        for (var i = 0; i < owners; i++)
          BullSetupOwner(
            id: 'owner-$i',
            label: 'Database ${i + 1}',
            state: i < admitted
                ? BullSetupOwnerState.admitted
                : step == 1 && i == admitted
                ? (fault
                      ? BullSetupOwnerState.failed
                      : BullSetupOwnerState.inFlight)
                : BullSetupOwnerState.pending,
          ),
      ],
      phases: [
        for (var i = 2; i < steps.length; i++)
          BullSetupPhase(
            label: steps[i],
            indeterminate: i == 3 && step == 3 && !fault,
            state: i < step
                ? BullSetupPhaseState.done
                : i == step
                ? (fault
                      ? BullSetupPhaseState.failed
                      : BullSetupPhaseState.active)
                : BullSetupPhaseState.pending,
          ),
      ],
      failure: fault && step == 0 ? BullSetupArchFailure.centre : null,
    );
  } else if (network == BullPaymentNetwork.walletSetup) {
    final ready = done.clamp(0, 3);
    const accounts = [
      ('Bitcoin', BullSetupAccent.orange),
      ('Liquid', BullSetupAccent.teal),
      ('Lightning', BullSetupAccent.yellow),
    ];
    setup = BullWalletSetupScene(
      accounts: [
        for (var i = 0; i < accounts.length; i++)
          BullSetupAccount(
            id: 'account-$i',
            label: accounts[i].$1,
            accent: accounts[i].$2,
            state: i < ready
                ? BullSetupAccountState.ready
                : i == ready
                ? (fault
                      ? BullSetupAccountState.failed
                      : BullSetupAccountState.creating)
                : BullSetupAccountState.absent,
          ),
      ],
      secretState: secret,
      backup: backup,
      walletLabel: 'Main wallet',
      backupLabel: 'Encrypted backup',
    );
  }
  final exchange = network == BullPaymentNetwork.exchange
      ? BullExchangeScene(
          kind: exchangeKind,
          wallet: exchangeWallet,
          legs: const [
            BullExchangeLeg.payin,
            BullExchangeLeg.seal,
            BullExchangeLeg.seal,
            BullExchangeLeg.payout,
          ],
          broadcastSteps: const {1},
        )
      : null;
  return BullPaymentProgress(
    steps: steps,
    completed: done,
    setup: setup,
    exchange: exchange,
    currentState: state,
    failedAt: failed,
    skippedAt: phase == BullPaymentPhase.success ? null : skippedAt,
    refund: refunding ? refund : null,
    swapRoute: network == BullPaymentNetwork.boltz ? swapRoute : null,
    currentFraction: network == BullPaymentNetwork.arkExit ? fraction : null,
    sentStep: switch (network) {
      BullPaymentNetwork.bitcoin => 2,
      BullPaymentNetwork.liquid => 1,
      _ => null,
    },
  );
}

/// The headline the owner would show for [progress] in [phase].
String animationStatus(BullPaymentPhase phase, BullPaymentProgress progress) {
  if (progress.setup is BullAppSetupScene) {
    if (phase == BullPaymentPhase.success) return 'Ready';
    if (progress.failedAt case final failed?) {
      return '${progress.steps[failed]} paused';
    }
    return switch (progress.completed) {
      0 => 'Preparing migration',
      1 => 'Preparing your app...',
      _ => progress.steps[progress.current ?? progress.total - 1],
    };
  }
  return switch (phase) {
    BullPaymentPhase.initiated => 'Preparing',
    BullPaymentPhase.sending => progress.steps[progress.current ?? 0],
    BullPaymentPhase.success => progress.steps.last,
    BullPaymentPhase.failed => 'Something went wrong',
  };
}

AnimationPaymentState _paymentKnobs(
  m.BuildContext context,
  List<BullPaymentNetwork> networks,
) {
  final network = _pick(context, 'network', networks);
  final phase = _pick(
    context,
    'phase',
    BullPaymentPhase.values,
    initial: BullPaymentPhase.sending,
  );
  final direction = _pick(context, 'direction', BullPaymentDirection.values);
  final total = animationStepLabels(network).length;
  final completed = _count(context, 'steps completed', total, 1);
  final failedAt = context.knobs.int.slider(
    label: 'failed at (-1 = last reached)',
    initialValue: -1,
    min: -1,
    max: total - 1,
  );
  final state = _pick(context, 'current step', BullPaymentStepState.values);
  final skippedAt = network == BullPaymentNetwork.bitcoin
      ? context.knobs.int.slider(
          label: 'skipped at (-1 = none)',
          initialValue: -1,
          min: -1,
          max: total - 1,
        )
      : -1;
  final swaps = switch (network) {
    BullPaymentNetwork.boltz || BullPaymentNetwork.lightning => true,
    _ => false,
  };
  final refund = swaps
      ? _pickOrNone(context, 'refund', BullPaymentRefund.values)
      : null;
  final swapRoute = network == BullPaymentNetwork.boltz
      ? _pick(context, 'route', BullSwapRoute.values)
      : BullSwapRoute.bitcoinToLiquid;
  final fraction = network == BullPaymentNetwork.arkExit
      ? context.knobs.double.slider(
          label: 'timelock elapsed',
          initialValue: .4,
          min: 0,
          max: 1,
          divisions: 20,
        )
      : null;
  final setupFault = network.isSetup
      ? context.knobs.boolean(label: 'setup fails')
      : false;
  final kind = network == BullPaymentNetwork.exchange
      ? _pick(context, 'order', BullExchangeKind.values)
      : BullExchangeKind.buy;
  final wallet = network == BullPaymentNetwork.exchange
      ? _pick(context, 'wallet', BullExchangeWallet.values)
      : BullExchangeWallet.bitcoin;
  final secret = network == BullPaymentNetwork.walletSetup
      ? _pick(
          context,
          'secret',
          BullSetupSecretState.values,
          initial: BullSetupSecretState.resolved,
        )
      : BullSetupSecretState.resolved;
  final backup = network == BullPaymentNetwork.walletSetup
      ? _pick(
          context,
          'backup',
          BullSetupBackupState.values,
          initial: BullSetupBackupState.active,
        )
      : BullSetupBackupState.active;
  return (
    network: network,
    phase: phase,
    direction: direction,
    progress: animationProgress(
      network,
      phase,
      completed: completed,
      failedAt: failedAt < 0 ? null : failedAt,
      skippedAt: skippedAt < 0 ? null : skippedAt,
      state: state,
      refund: refund,
      swapRoute: swapRoute,
      fraction: fraction,
      setupFault: setupFault,
      exchangeKind: kind,
      exchangeWallet: wallet,
      secret: secret,
      backup: backup,
    ),
  );
}

/// A whole run of [network]: preparing, each step confirmed in turn, then
/// [outcome] (a failure stops at the middle step), held for its finale and
/// [pause] seconds.
AnimationScript<AnimationPaymentState> animationPaymentScript(
  BullPaymentNetwork network, {
  BullPaymentDirection direction = BullPaymentDirection.outgoing,
  AnimationOutcome outcome = AnimationOutcome.success,
  double pause = 2,
}) {
  const start = .8;
  const step = 1.2;
  const finale = 3.0;
  final total = animationStepLabels(network).length;
  final last = outcome == AnimationOutcome.success ? total : total ~/ 2;
  AnimationPaymentState state(BullPaymentPhase phase, int completed) => (
    network: network,
    phase: phase,
    direction: direction,
    progress: animationProgress(
      network,
      phase,
      completed: completed,
      failedAt: phase == BullPaymentPhase.failed ? completed : null,
    ),
  );
  final end = start + step * last;
  return (
    beats: [
      (at: 0, state: state(BullPaymentPhase.initiated, 0)),
      for (var done = 0; done < last; done++)
        (at: start + step * done, state: state(BullPaymentPhase.sending, done)),
      (
        at: end,
        state: outcome == AnimationOutcome.success
            ? state(BullPaymentPhase.success, total)
            : state(BullPaymentPhase.failed, last),
      ),
    ],
    length: end + finale + pause,
  );
}

m.Widget _paymentLive(
  m.BuildContext context,
  List<BullPaymentNetwork> networks,
) {
  final live = _liveKnobs(context);
  if (!live.auto) {
    final elapsed = _time(context, 'time (s)', initial: 1, max: 6);
    final state = _paymentKnobs(context, networks);
    return _liveFrame(
      context,
      m.SizedBox(
        width: 420,
        child: animationPaymentFrame(state, elapsed, reduced: live.reduced),
      ),
    );
  }
  final network = _pick(context, 'network', networks);
  final direction = _pick(context, 'direction', BullPaymentDirection.values);
  final outcome = _outcomeKnob(context);
  final pause = _pauseKnob(context);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 390,
      height: 780,
      child: _motion(
        context,
        live.reduced,
        AnimationLoop<AnimationPaymentState>(
          key: m.ValueKey((network, direction, outcome, pause)),
          script: animationPaymentScript(
            network,
            direction: direction,
            outcome: outcome,
            pause: pause,
          ),
          builder: (key, state) => BullPaymentTransition(
            key: key,
            network: state.network,
            phase: state.phase,
            direction: state.direction,
            progress: state.progress,
            status: animationStatus(state.phase, state.progress),
            amount: network == BullPaymentNetwork.appSetup
                ? null
                : const m.Text('0.0042 BTC'),
            fiat: '≈ 250.00 USD',
            onDone: () {},
          ),
        ),
      ),
    ),
  );
}

/// One frozen frame of [state] at [elapsed] seconds.
m.Widget animationPaymentFrame(
  AnimationPaymentState state,
  double elapsed, {
  bool reduced = false,
}) => BullPaymentScenePreview(
  network: state.network,
  phase: state.phase,
  direction: state.direction,
  progress: state.progress,
  elapsed: elapsed,
  reduced: reduced,
  // A direct on-chain payment draws its broadcast pulse from the moment the
  // owner reported it.
  sentElapsed:
      state.network == BullPaymentNetwork.bitcoin &&
          state.phase == BullPaymentPhase.sending &&
          state.progress.hasReachedSent
      ? elapsed
      : null,
);

/// Every phase of [network] at a few instants, the steps of [state] applied
/// the way each phase implies them.
m.Widget animationPaymentStoryboard(AnimationPaymentState state) {
  const times = [0.0, .6, 1.2, 2.4];
  // Show the paired stones, filling pillars, pendulum flash and final hold.
  const archFinale = [.6, 1.295, 1.855, 2.4];
  final network = state.network;
  final base = state.progress;
  bool showArchFinale(BullPaymentPhase phase) =>
      network == BullPaymentNetwork.appSetup &&
      phase == BullPaymentPhase.success;
  return AnimationStoryboard(
    cards: [
      for (final phase in BullPaymentPhase.values)
        for (final time in showArchFinale(phase) ? archFinale : times)
          AnimationStoryCard(
            frame: animationPaymentFrame((
              network: network,
              phase: phase,
              direction: state.direction,
              progress: animationProgress(
                network,
                phase,
                completed: base.completed,
                failedAt: base.failedAt,
                skippedAt: base.skippedAt,
                state: base.currentState,
                refund: base.refund,
                fraction: base.currentFraction,
                setupFault:
                    !showArchFinale(phase) && (base.setup?.fault ?? false),
                exchangeKind: base.exchange?.kind ?? BullExchangeKind.buy,
                exchangeWallet:
                    base.exchange?.wallet ?? BullExchangeWallet.bitcoin,
              ),
            ), time),
            caption: '${phase.name} · $time s',
          ),
    ],
  );
}

m.Widget _paymentStoryboardCase(
  m.BuildContext context,
  List<BullPaymentNetwork> networks,
) => animationPaymentStoryboard(_paymentKnobs(context, networks));

const _paymentNetworks = [
  BullPaymentNetwork.bitcoin,
  BullPaymentNetwork.lightning,
  BullPaymentNetwork.liquid,
  BullPaymentNetwork.boltz,
];
const _arkNetworks = [BullPaymentNetwork.ark, BullPaymentNetwork.arkExit];
const _onboardingNetworks = [
  BullPaymentNetwork.appSetup,
  BullPaymentNetwork.walletSetup,
];
const _exchangeNetworks = [BullPaymentNetwork.exchange];

// Payment

@widgetbook.UseCase(
  name: 'Live',
  type: BullPaymentTransition,
  path: '[Animations]/Payment',
)
m.Widget animationsPaymentLive(m.BuildContext context) =>
    _paymentLive(context, _paymentNetworks);

@widgetbook.UseCase(
  name: 'Storyboard',
  type: BullPaymentTransition,
  path: '[Animations]/Payment',
)
m.Widget animationsPaymentStoryboard(m.BuildContext context) =>
    _paymentStoryboardCase(context, _paymentNetworks);

// Ark

@widgetbook.UseCase(
  name: 'Live',
  type: BullPaymentTransition,
  path: '[Animations]/Ark',
)
m.Widget animationsArkLive(m.BuildContext context) =>
    _paymentLive(context, _arkNetworks);

@widgetbook.UseCase(
  name: 'Storyboard',
  type: BullPaymentTransition,
  path: '[Animations]/Ark',
)
m.Widget animationsArkStoryboard(m.BuildContext context) =>
    _paymentStoryboardCase(context, _arkNetworks);

// Onboarding

@widgetbook.UseCase(
  name: 'Live',
  type: BullPaymentTransition,
  path: '[Animations]/Onboarding',
)
m.Widget animationsOnboardingLive(m.BuildContext context) =>
    _paymentLive(context, _onboardingNetworks);

@widgetbook.UseCase(
  name: 'Storyboard',
  type: BullPaymentTransition,
  path: '[Animations]/Onboarding',
)
m.Widget animationsOnboardingStoryboard(m.BuildContext context) =>
    _paymentStoryboardCase(context, _onboardingNetworks);

// Exchange

@widgetbook.UseCase(
  name: 'Live',
  type: BullPaymentTransition,
  path: '[Animations]/Exchange',
)
m.Widget animationsExchangeLive(m.BuildContext context) =>
    _paymentLive(context, _exchangeNetworks);

@widgetbook.UseCase(
  name: 'Storyboard',
  type: BullPaymentTransition,
  path: '[Animations]/Exchange',
)
m.Widget animationsExchangeStoryboard(m.BuildContext context) =>
    _paymentStoryboardCase(context, _exchangeNetworks);

// ---------------------------------------------------------------------------
// RecoverBull: Tor connection
// ---------------------------------------------------------------------------

/// Everything the connection knobs decide.
typedef AnimationConnectionState = ({
  BullConnectionPose pose,
  BullConnectionRoute route,
  bool filterPlate,
  List<BullConnectionStep> steps,
});

/// Three connection steps for [pose]: those before [reached] are done, the
/// one at [reached] shows what the pose says, the others wait.
List<BullConnectionStep> animationConnectionSteps(
  BullConnectionPose pose,
  int reached,
) {
  const labels = ['Tor network', 'Bridge', 'Key server'];
  final current = switch (pose) {
    BullConnectionPose.idle => BullConnectionStepState.waiting,
    BullConnectionPose.searching ||
    BullConnectionPose.probing => BullConnectionStepState.active,
    BullConnectionPose.held => BullConnectionStepState.held,
    BullConnectionPose.connected => BullConnectionStepState.done,
    BullConnectionPose.failed => BullConnectionStepState.failed,
  };
  return [
    for (var i = 0; i < labels.length; i++)
      (
        label: labels[i],
        state: pose == BullConnectionPose.connected || i < reached
            ? BullConnectionStepState.done
            : i == reached
            ? current
            : BullConnectionStepState.waiting,
        status: pose == BullConnectionPose.connected || i < reached
            ? 'Ready'
            : i == reached
            ? switch (current) {
                BullConnectionStepState.waiting => 'Waiting',
                BullConnectionStepState.active => 'Connecting',
                BullConnectionStepState.held => 'Paused',
                BullConnectionStepState.done => 'Ready',
                BullConnectionStepState.failed => 'Failed',
              }
            : 'Waiting',
      ),
  ];
}

/// The headline the owner would show for [pose].
String animationConnectionStatus(BullConnectionPose pose) => switch (pose) {
  BullConnectionPose.idle => 'Ready to connect',
  BullConnectionPose.searching => 'Looking for a route',
  BullConnectionPose.held => 'Waiting for the network',
  BullConnectionPose.probing => 'Testing the route',
  BullConnectionPose.connected => 'Connected privately',
  BullConnectionPose.failed => 'Could not connect',
};

AnimationConnectionState _connectionKnobs(m.BuildContext context) {
  final pose = _pick(
    context,
    'pose',
    BullConnectionPose.values,
    initial: BullConnectionPose.searching,
  );
  final route = _pick(
    context,
    'route',
    BullConnectionRoute.values,
    initial: BullConnectionRoute.direct,
  );
  final filterPlate = context.knobs.boolean(label: 'filter plate');
  final reached = _count(context, 'steps reached', 2, 1);
  return (
    pose: pose,
    route: route,
    filterPlate: filterPlate,
    steps: animationConnectionSteps(pose, reached),
  );
}

/// One frozen connection frame.
m.Widget animationConnectionFrame(
  AnimationConnectionState state, {
  double search = 0,
  double terminal = 0,
  bool still = false,
}) => BullRecoverBullConnectionPreview(
  pose: state.pose,
  route: state.route,
  steps: state.steps,
  filterPlate: state.filterPlate,
  search: search,
  terminal: terminal,
  still: still,
);

/// Each pose of the connection, with the route and plate of [state].
m.Widget animationConnectionStoryboard(AnimationConnectionState state) {
  return AnimationStoryboard(
    cards: [
      for (final pose in BullConnectionPose.values)
        AnimationStoryCard(
          frame: animationConnectionFrame(
            (
              pose: pose,
              route: state.route,
              filterPlate: state.filterPlate,
              steps: animationConnectionSteps(
                pose,
                state.steps.indexWhere(
                  (s) => s.state != BullConnectionStepState.done,
                ),
              ),
            ),
            search: 1.2,
            terminal: 1.2,
          ),
          caption: '${pose.name} · ${state.route.name}',
        ),
    ],
  );
}

/// A whole connection: idle, a route search over each step, the probe, then
/// [outcome], held for its finale and [pause] seconds.
AnimationScript<AnimationConnectionState> animationConnectionScript({
  BullConnectionRoute route = BullConnectionRoute.direct,
  bool filterPlate = false,
  AnimationOutcome outcome = AnimationOutcome.success,
  double pause = 2,
}) {
  AnimationConnectionState state(BullConnectionPose pose, int reached) => (
    pose: pose,
    route: route,
    filterPlate: filterPlate,
    steps: animationConnectionSteps(pose, reached),
  );
  const end = 4.8;
  return (
    beats: [
      (at: 0, state: state(BullConnectionPose.idle, 0)),
      (at: .6, state: state(BullConnectionPose.searching, 0)),
      (at: 2, state: state(BullConnectionPose.searching, 1)),
      (at: 3.4, state: state(BullConnectionPose.probing, 2)),
      (
        at: end,
        state: state(
          outcome == AnimationOutcome.success
              ? BullConnectionPose.connected
              : BullConnectionPose.failed,
          2,
        ),
      ),
    ],
    length: end + 2.35 + pause,
  );
}

@widgetbook.UseCase(
  name: 'Live',
  type: BullRecoverBullConnection,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsConnectionLive(m.BuildContext context) {
  final live = _liveKnobs(context);
  if (!live.auto) {
    final search = _time(context, 'search time (s)', initial: 1, max: 6);
    final terminal = _time(context, 'finale time (s)', initial: 0, max: 2.35);
    final state = _connectionKnobs(context);
    return _liveFrame(
      context,
      m.SizedBox(
        width: 420,
        child: animationConnectionFrame(
          state,
          search: search,
          terminal: terminal,
          still: live.reduced,
        ),
      ),
    );
  }
  final route = _pick(
    context,
    'route',
    BullConnectionRoute.values,
    initial: BullConnectionRoute.direct,
  );
  final filterPlate = context.knobs.boolean(label: 'filter plate');
  final outcome = _outcomeKnob(context);
  final pause = _pauseKnob(context);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 360,
      child: _motion(
        context,
        live.reduced,
        m.SingleChildScrollView(
          child: AnimationLoop<AnimationConnectionState>(
            key: m.ValueKey((route, filterPlate, outcome, pause)),
            script: animationConnectionScript(
              route: route,
              filterPlate: filterPlate,
              outcome: outcome,
              pause: pause,
            ),
            builder: (key, state) => BullRecoverBullConnection(
              key: key,
              pose: state.pose,
              route: state.route,
              steps: state.steps,
              filterPlate: state.filterPlate,
              status: animationConnectionStatus(state.pose),
              explanation: 'Your key request travels through Tor.',
              transportLabel: state.route == BullConnectionRoute.snowflake
                  ? 'Snowflake bridge'
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(
  name: 'Storyboard',
  type: BullRecoverBullConnection,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsConnectionStoryboard(m.BuildContext context) =>
    animationConnectionStoryboard(_connectionKnobs(context));

// ---------------------------------------------------------------------------
// RecoverBull: vault
// ---------------------------------------------------------------------------

/// Everything the vault knobs decide.
typedef AnimationVaultState = ({
  BullVaultFlow flow,
  BullVaultProgress progress,
  BullVaultFailure? failure,
  bool resume,
});

/// The made-up step labels of [flow].
List<String> animationVaultSteps(BullVaultFlow flow) {
  const create = [
    'Vault key',
    'Encrypted vault',
    'Vault saved',
    'Encryption key',
    'Vault key encrypted',
    'Vault key saved',
  ];
  const recover = [
    'Encryption key',
    'Vault key fetched',
    'Vault key decrypted',
    'Vault fetched',
    'Vault decrypted',
    'Wallet recovered',
  ];
  return switch (flow) {
    BullVaultFlow.create => create,
    BullVaultFlow.recover || BullVaultFlow.test => recover,
    BullVaultFlow.revealKey => recover.sublist(0, 3),
    BullVaultFlow.unlockWithKey ||
    BullVaultFlow.verifyWithKey => recover.sublist(3),
  };
}

AnimationVaultState _vaultKnobs(m.BuildContext context) {
  final flow = _pick(
    context,
    'flow',
    BullVaultFlow.values,
    initial: BullVaultFlow.recover,
  );
  final progress = _pick(context, 'progress', BullVaultProgress.values);
  final failure = _pickOrNone(context, 'failure', BullVaultFailure.values);
  final resume = context.knobs.boolean(label: 'resume at the last step');
  return (flow: flow, progress: progress, failure: failure, resume: resume);
}

/// A whole vault run of [flow]: working, the key server answer when the flow
/// asks it, then the outcome ([failure] when given, else done), held until the
/// timeline settles and [pause] seconds.
AnimationScript<AnimationVaultState> animationVaultScript(
  BullVaultFlow flow, {
  BullVaultFailure? failure,
  double pause = 2,
}) {
  final asksKey = switch (flow) {
    BullVaultFlow.recover ||
    BullVaultFlow.test ||
    BullVaultFlow.revealKey => true,
    _ => false,
  };
  final keyFails = switch (failure) {
    BullVaultFailure.keyServer ||
    BullVaultFailure.wrongPassword ||
    BullVaultFailure.rateLimited => true,
    _ => false,
  };
  final answered = asksKey && !keyFails;
  AnimationVaultState state(
    BullVaultProgress progress, [
    BullVaultFailure? f,
  ]) => (flow: flow, progress: progress, failure: f, resume: false);
  final last = failure == null
      ? state(BullVaultProgress.done)
      : state(
          answered ? BullVaultProgress.keyReady : BullVaultProgress.working,
          failure,
        );
  const end = 2.0;
  final instants = BullRecoverBullVaultPreview.keyInstants(
    flow,
    progress: last.progress,
    failure: last.failure,
  );
  final settled = instants.isEmpty ? 0.0 : instants.last.at;
  return (
    beats: [
      (at: 0, state: state(BullVaultProgress.working)),
      if (answered) (at: 1, state: state(BullVaultProgress.keyReady)),
      (at: end, state: last),
    ],
    length: (settled > end + 1 ? settled : end + 1) + pause,
  );
}

m.Widget _vaultWidget(m.Key key, AnimationVaultState state) {
  final steps = animationVaultSteps(state.flow);
  return BullRecoverBullVault(
    key: key,
    flow: state.flow,
    progress: state.progress,
    failure: state.failure,
    resume: state.resume,
    steps: steps,
    captions: [
      for (final step in steps)
        (title: step, description: 'What happens during "$step".'),
    ],
    outcome: state.failure != null
        ? (
            title: 'It stopped',
            description: 'The scene froze on the failing step.',
          )
        : state.progress == BullVaultProgress.done
        ? (title: 'All done', description: 'Every step was confirmed.')
        : null,
  );
}

@widgetbook.UseCase(
  name: 'Live',
  type: BullRecoverBullVault,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsVaultLive(m.BuildContext context) {
  final live = _liveKnobs(context);
  if (!live.auto) {
    final at = _time(context, 'time (s)', initial: 3, max: 12);
    final state = _vaultKnobs(context);
    return _liveFrame(
      context,
      m.SizedBox(
        width: 420,
        child: BullRecoverBullVaultPreview(
          flow: state.flow,
          progress: state.progress,
          failure: state.failure,
          resume: state.resume,
          steps: animationVaultSteps(state.flow),
          at: at,
          reduced: live.reduced,
        ),
      ),
    );
  }
  final flow = _pick(
    context,
    'flow',
    BullVaultFlow.values,
    initial: BullVaultFlow.recover,
  );
  final outcome = _outcomeKnob(context);
  final failure = outcome == AnimationOutcome.fail
      ? _pick(
          context,
          'failure',
          BullVaultFailure.values,
          initial: BullVaultFailure.keyServer,
        )
      : null;
  final pause = _pauseKnob(context);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 360,
      child: _motion(
        context,
        live.reduced,
        m.SingleChildScrollView(
          child: AnimationLoop<AnimationVaultState>(
            key: m.ValueKey((flow, failure, pause)),
            script: animationVaultScript(flow, failure: failure, pause: pause),
            builder: _vaultWidget,
          ),
        ),
      ),
    ),
  );
}

/// The key instants of [state], derived from the vault timeline.
m.Widget animationVaultStoryboard(AnimationVaultState state) {
  final steps = animationVaultSteps(state.flow);
  final instants = BullRecoverBullVaultPreview.keyInstants(
    state.flow,
    progress: state.progress,
    failure: state.failure,
    resume: state.resume,
  );
  return AnimationStoryboard(
    cards: [
      for (final instant in instants)
        AnimationStoryCard(
          frame: BullRecoverBullVaultPreview(
            flow: state.flow,
            progress: state.progress,
            failure: state.failure,
            resume: state.resume,
            steps: steps,
            at: instant.at,
          ),
          caption:
              '${instant.at.toStringAsFixed(2)} s · ${instant.kind.name} · '
              'step ${instant.step + 1}/${steps.length}',
        ),
    ],
  );
}

@widgetbook.UseCase(
  name: 'Storyboard',
  type: BullRecoverBullVault,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsVaultStoryboard(m.BuildContext context) =>
    animationVaultStoryboard(_vaultKnobs(context));
