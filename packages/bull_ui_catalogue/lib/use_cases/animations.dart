// Animation workshop: every bull_ui animation, without a backend.
//
// The `[Animations]` folders mirror `packages/bull_ui/lib/src/animations/`.
// Each family has two use cases that share the same state controls.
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

import '../catalogue_story.dart';

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

/// Wraps [child] in a MediaQuery that asks for reduced motion when [reduced].
m.Widget _motion(m.BuildContext context, bool reduced, m.Widget child) =>
    reduced
    ? m.MediaQuery(
        data: m.MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child,
      )
    : child;

SingleArg<T> _choice<T extends Enum>(
  String name,
  List<T> options, {
  T? initial,
}) => SingleArg(
  initial ?? options.first,
  name: name,
  values: options,
  labelBuilder: (value) => value.name,
);

NullableSingleArg<T> _optionalChoice<T extends Enum>(
  String name,
  List<T> values,
) => NullableSingleArg(
  null,
  name: name,
  values: values,
  labelBuilder: (value) => value.name,
);

IntArg _count(
  String name, {
  required int min,
  required int max,
  required int initial,
}) => IntArg(
  initial,
  name: name,
  style: SliderIntArgStyle(min: min, max: max, divisions: max - min),
);

DoubleArg _time(
  String name, {
  required double initial,
  required double max,
  int? divisions,
}) => DoubleArg(
  initial,
  name: name,
  style: SliderDoubleArgStyle(
    min: 0,
    max: max,
    divisions: divisions ?? (max * 20).round(),
  ),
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

/// Controls shared by the live animation stories.
final class _ReplayArgs {
  final auto = BoolArg(true, name: 'auto replay');
  final reduced = BoolArg(false, name: 'reduced motion');
  final outcome = _choice('outcome', AnimationOutcome.values);
  final pause = _time(
    'pause between loops (s)',
    initial: 2,
    max: 10,
    divisions: 20,
  );

  List<Arg<Object?>> get list => [auto, reduced, outcome, pause];
}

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
        'Sending to swap',
        'Sent to swap',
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
        'Sending to swap',
        'Sent to swap',
        'Ready to claim',
        'Claim sent',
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
        'Ready to claim',
        'Claimed',
      ],
      BullPaymentNetwork.exchange => const [
        'Bought',
        'Preparing',
        'In batch',
        'Sent',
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

/// The state of a payment animation.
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
  m.BuildContext context, {
  required BullPaymentNetwork network,
  required BullPaymentDirection direction,
  required AnimationOutcome outcome,
  required double pause,
  required bool reduced,
}) {
  return _liveFrame(
    context,
    m.SizedBox(
      width: 390,
      height: 780,
      child: _motion(
        context,
        reduced,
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

/// Whether [network] is a swap that can be refunded.
bool _refunds(BullPaymentNetwork network) => switch (network) {
  BullPaymentNetwork.boltz || BullPaymentNetwork.lightning => true,
  _ => false,
};

CataloguePreview _paymentPreview(
  List<BullPaymentNetwork> networks, {
  bool live = false,
}) {
  final replay = live ? _ReplayArgs() : null;
  final elapsed = live ? _time('time (s)', initial: 1, max: 6) : null;
  final network = _choice('network', networks);
  final direction = _choice('direction', BullPaymentDirection.values);
  final phase = _choice(
    'phase',
    BullPaymentPhase.values,
    initial: BullPaymentPhase.sending,
  );
  final total = networks
      .map((item) => animationStepLabels(item).length)
      .reduce((a, b) => a > b ? a : b);
  final completed = _count('steps completed', min: 0, max: total, initial: 1);
  final failedAt = _count(
    'failed at (-1 = last reached)',
    min: -1,
    max: total - 1,
    initial: -1,
  );
  final step = _choice('current step', BullPaymentStepState.values);
  final skippedAt = networks.contains(BullPaymentNetwork.bitcoin)
      ? _count(
          'skipped at (-1 = none)',
          min: -1,
          max: animationStepLabels(BullPaymentNetwork.bitcoin).length - 1,
          initial: -1,
        )
      : null;
  final refund = networks.any(_refunds)
      ? _optionalChoice('refund', BullPaymentRefund.values)
      : null;
  final swapRoute = networks.contains(BullPaymentNetwork.boltz)
      ? _choice('route', BullSwapRoute.values)
      : null;
  final fraction = networks.contains(BullPaymentNetwork.arkExit)
      ? _time('timelock elapsed', initial: .4, max: 1)
      : null;
  final setupFault = networks.any((item) => item.isSetup)
      ? BoolArg(false, name: 'setup fails')
      : null;
  final kind = networks.contains(BullPaymentNetwork.exchange)
      ? _choice('order', BullExchangeKind.values)
      : null;
  final wallet = networks.contains(BullPaymentNetwork.exchange)
      ? _choice('wallet', BullExchangeWallet.values)
      : null;
  final secret = networks.contains(BullPaymentNetwork.walletSetup)
      ? _choice(
          'secret',
          BullSetupSecretState.values,
          initial: BullSetupSecretState.resolved,
        )
      : null;
  final backup = networks.contains(BullPaymentNetwork.walletSetup)
      ? _choice(
          'backup',
          BullSetupBackupState.values,
          initial: BullSetupBackupState.active,
        )
      : null;

  return (
    args: [
      ...?replay?.list,
      ?elapsed,
      network,
      direction,
      phase,
      completed,
      failedAt,
      step,
      ?skippedAt,
      ?refund,
      ?swapRoute,
      ?fraction,
      ?setupFault,
      ?kind,
      ?wallet,
      ?secret,
      ?backup,
    ],
    builder: (context) {
      final selected = network.value;
      final selectedDirection = direction.value;
      if (replay != null && replay.auto.value) {
        return _paymentLive(
          context,
          network: selected,
          direction: selectedDirection,
          outcome: replay.outcome.value,
          pause: replay.pause.value,
          reduced: replay.reduced.value,
        );
      }
      final lastStep = animationStepLabels(selected).length - 1;
      final failed = failedAt.value.clamp(-1, lastStep);
      final skipped = selected == BullPaymentNetwork.bitcoin
          ? skippedAt?.value
          : null;
      final state = (
        network: selected,
        phase: phase.value,
        direction: selectedDirection,
        progress: animationProgress(
          selected,
          phase.value,
          completed: completed.value,
          failedAt: failed < 0 ? null : failed,
          skippedAt: skipped != null && skipped >= 0 ? skipped : null,
          state: step.value,
          refund: _refunds(selected) ? refund?.value : null,
          swapRoute: swapRoute?.value ?? BullSwapRoute.bitcoinToLiquid,
          fraction: fraction?.value,
          setupFault: setupFault?.value ?? false,
          exchangeKind: kind?.value ?? BullExchangeKind.buy,
          exchangeWallet: wallet?.value ?? BullExchangeWallet.bitcoin,
          secret: secret?.value ?? BullSetupSecretState.resolved,
          backup: backup?.value ?? BullSetupBackupState.active,
        ),
      );
      if (replay == null || elapsed == null) {
        return animationPaymentStoryboard(state);
      }
      return _liveFrame(
        context,
        m.SizedBox(
          width: 420,
          child: animationPaymentFrame(
            state,
            elapsed.value,
            reduced: replay.reduced.value,
          ),
        ),
      );
    },
  );
}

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

CataloguePreview animationsPaymentLive() =>
    _paymentPreview(_paymentNetworks, live: true);
CataloguePreview animationsPaymentStoryboard() =>
    _paymentPreview(_paymentNetworks);
CataloguePreview animationsArkLive() =>
    _paymentPreview(_arkNetworks, live: true);
CataloguePreview animationsArkStoryboard() => _paymentPreview(_arkNetworks);
CataloguePreview animationsOnboardingLive() =>
    _paymentPreview(_onboardingNetworks, live: true);
CataloguePreview animationsOnboardingStoryboard() =>
    _paymentPreview(_onboardingNetworks);
CataloguePreview animationsExchangeLive() =>
    _paymentPreview(_exchangeNetworks, live: true);
CataloguePreview animationsExchangeStoryboard() =>
    _paymentPreview(_exchangeNetworks);

// ---------------------------------------------------------------------------
// RecoverBull: Tor connection
// ---------------------------------------------------------------------------

/// The state of a connection animation.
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

CataloguePreview _connectionPreview({bool live = false}) {
  final replay = live ? _ReplayArgs() : null;
  final search = live ? _time('search time (s)', initial: 1, max: 6) : null;
  final terminal = live
      ? _time('finale time (s)', initial: 0, max: 2.35)
      : null;
  final pose = _choice(
    'pose',
    BullConnectionPose.values,
    initial: BullConnectionPose.searching,
  );
  final route = _choice(
    'route',
    BullConnectionRoute.values,
    initial: BullConnectionRoute.direct,
  );
  final plate = BoolArg(false, name: 'filter plate');
  final reached = _count('steps reached', min: 0, max: 2, initial: 1);
  return (
    args: [...?replay?.list, ?search, ?terminal, pose, route, plate, reached],
    builder: (context) {
      if (replay != null && replay.auto.value) {
        return _connectionLive(
          context,
          route: route.value,
          filterPlate: plate.value,
          outcome: replay.outcome.value,
          pause: replay.pause.value,
          reduced: replay.reduced.value,
        );
      }
      final state = (
        pose: pose.value,
        route: route.value,
        filterPlate: plate.value,
        steps: animationConnectionSteps(pose.value, reached.value),
      );
      if (replay == null || search == null || terminal == null) {
        return animationConnectionStoryboard(state);
      }
      return _liveFrame(
        context,
        m.SizedBox(
          width: 420,
          child: animationConnectionFrame(
            state,
            search: search.value,
            terminal: terminal.value,
            still: replay.reduced.value,
          ),
        ),
      );
    },
  );
}

m.Widget _connectionLive(
  m.BuildContext context, {
  required BullConnectionRoute route,
  required bool filterPlate,
  required AnimationOutcome outcome,
  required double pause,
  required bool reduced,
}) {
  return _liveFrame(
    context,
    m.SizedBox(
      width: 360,
      child: _motion(
        context,
        reduced,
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

CataloguePreview animationsConnectionLive() => _connectionPreview(live: true);
CataloguePreview animationsConnectionStoryboard() => _connectionPreview();

// ---------------------------------------------------------------------------
// RecoverBull: vault
// ---------------------------------------------------------------------------

/// The state of a vault animation.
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

CataloguePreview _vaultPreview({bool live = false}) {
  final replay = live ? _ReplayArgs() : null;
  final at = live ? _time('time (s)', initial: 3, max: 12) : null;
  final flow = _choice(
    'flow',
    BullVaultFlow.values,
    initial: BullVaultFlow.recover,
  );
  final progress = _choice('progress', BullVaultProgress.values);
  final failure = _optionalChoice('failure', BullVaultFailure.values);
  final resume = BoolArg(false, name: 'resume at the last step');
  return (
    args: [...?replay?.list, ?at, flow, progress, failure, resume],
    builder: (context) {
      if (replay != null && replay.auto.value) {
        return _vaultLive(
          context,
          flow: flow.value,
          failure: replay.outcome.value == AnimationOutcome.fail
              ? failure.value ?? BullVaultFailure.keyServer
              : null,
          pause: replay.pause.value,
          reduced: replay.reduced.value,
        );
      }
      final state = (
        flow: flow.value,
        progress: progress.value,
        failure: failure.value,
        resume: resume.value,
      );
      if (replay == null || at == null) return animationVaultStoryboard(state);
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
            at: at.value,
            reduced: replay.reduced.value,
          ),
        ),
      );
    },
  );
}

m.Widget _vaultLive(
  m.BuildContext context, {
  required BullVaultFlow flow,
  required BullVaultFailure? failure,
  required double pause,
  required bool reduced,
}) {
  return _liveFrame(
    context,
    m.SizedBox(
      width: 360,
      child: _motion(
        context,
        reduced,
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

CataloguePreview animationsVaultLive() => _vaultPreview(live: true);
CataloguePreview animationsVaultStoryboard() => _vaultPreview();
