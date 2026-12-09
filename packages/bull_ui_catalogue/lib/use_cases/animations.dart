// Animation workshop: every bull_ui animation, without a backend.
//
// The `[Animations]` folders mirror `packages/bull_ui/lib/src/animations/`.
// Each family has three use cases that share the same state knobs:
//
// - Live: the real public widget, playing from its start. With `auto replay`
//   (on by default) it starts again every loop; change `replay` to restart it
//   by hand.
// - Frame: one frozen instant, painted by the production painters through
//   `package:bull_ui/preview.dart`. Move the time slider to scrub.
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

/// Knobs every live use case shares.
typedef AnimationLiveKnobs = ({
  bool reduced,
  bool auto,
  double period,
  int replay,
});

/// Reads the live knobs. With a known animation [length] in seconds, a loop
/// lasts that length plus a pause knob; otherwise the loop length is a knob.
AnimationLiveKnobs _liveKnobs(m.BuildContext context, {double? length}) => (
  auto: context.knobs.boolean(label: 'auto replay', initialValue: true),
  period: length == null
      ? context.knobs.double.slider(
          label: 'loop every (s)',
          initialValue: 6,
          min: 2,
          max: 30,
          divisions: 28,
        )
      : length +
            context.knobs.double.slider(
              label: 'pause between loops (s)',
              initialValue: 2,
              min: 0,
              max: 10,
              divisions: 20,
            ),
  reduced: context.knobs.boolean(label: 'reduced motion'),
  replay: context.knobs.int.slider(
    label: 'replay (change to restart)',
    initialValue: 0,
    min: 0,
    max: 20,
  ),
);

/// Builds a live animation and, while [knobs] ask for auto replay, rebuilds it
/// from its start every loop period.
class AnimationLoop extends m.StatefulWidget {
  final AnimationLiveKnobs knobs;
  final m.Widget Function(m.Key key) builder;

  const AnimationLoop({super.key, required this.knobs, required this.builder});

  @override
  m.State<AnimationLoop> createState() => _AnimationLoopState();
}

class _AnimationLoopState extends m.State<AnimationLoop>
    with m.SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _start = Duration.zero;
  int _cycle = 0;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(AnimationLoop old) {
    super.didUpdateWidget(old);
    if (old.knobs != widget.knobs) _sync();
  }

  /// Restarts the loop clock, or stops it when auto replay is off.
  void _sync() {
    _ticker.stop();
    _start = Duration.zero;
    if (widget.knobs.auto && !widget.knobs.reduced) _ticker.start();
  }

  void _tick(Duration elapsed) {
    final period = Duration(milliseconds: (widget.knobs.period * 1000).round());
    if (elapsed - _start < period) return;
    _start = elapsed;
    setState(() => _cycle++);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  m.Widget build(m.BuildContext context) =>
      widget.builder(m.ValueKey((widget.knobs.replay, _cycle)));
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
        'Invoice decoded',
        'Route found',
        'Payment sent',
        'Preimage received',
      ],
      BullPaymentNetwork.liquid => const [
        'Transaction prepared',
        'Outputs blinded',
        'Broadcast to the network',
        'Confirmed in a block',
      ],
      BullPaymentNetwork.boltz => const [
        'Swap created',
        'Lockup broadcast',
        'Lockup confirmed',
        'Invoice paid',
        'Claimed',
      ],
      BullPaymentNetwork.payjoin => const [
        'Original PSBT sent',
        'Proposal received',
        'Proposal signed',
        'Broadcast to the network',
        'Confirmed in a block',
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
        'Opening storage',
        'Deriving keys',
        'Loading wallets',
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
  double? fraction,
  bool setupFault = false,
  BullExchangeKind exchangeKind = BullExchangeKind.buy,
  BullExchangeWallet exchangeWallet = BullExchangeWallet.bitcoin,
  BullSetupSecretState secret = BullSetupSecretState.resolved,
  BullSetupBackupState backup = BullSetupBackupState.active,
}) {
  final steps = animationStepLabels(network);
  final total = steps.length;
  final done = switch (phase) {
    BullPaymentPhase.initiated => 0,
    BullPaymentPhase.success => total,
    _ => completed.clamp(0, total),
  };
  final failed = phase == BullPaymentPhase.failed
      ? (failedAt ?? done.clamp(0, total - 1))
      : null;
  final fault = setupFault || phase == BullPaymentPhase.failed;
  final ready = done.clamp(0, 3);
  BullSetupScene? setup;
  if (network == BullPaymentNetwork.appSetup) {
    const owners = ['Storage', 'Keys', 'Database'];
    setup = BullAppSetupScene(
      owners: [
        for (var i = 0; i < owners.length; i++)
          BullSetupOwner(
            id: 'owner-$i',
            label: owners[i],
            state: i < ready
                ? BullSetupOwnerState.admitted
                : i == ready
                ? (fault
                      ? BullSetupOwnerState.failed
                      : BullSetupOwnerState.inFlight)
                : BullSetupOwnerState.pending,
          ),
      ],
      phases: [
        for (var i = 0; i < steps.length; i++)
          BullSetupPhase(
            label: steps[i],
            indeterminate: false,
            state: i < ready
                ? BullSetupPhaseState.done
                : i == ready
                ? (fault
                      ? BullSetupPhaseState.failed
                      : BullSetupPhaseState.active)
                : BullSetupPhaseState.pending,
          ),
      ],
      failure: fault ? BullSetupArchFailure.centre : null,
      caption: 'Preparing your wallet',
    );
  } else if (network == BullPaymentNetwork.walletSetup) {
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
    refund: phase == BullPaymentPhase.failed ? refund : null,
    currentFraction: network == BullPaymentNetwork.arkExit ? fraction : null,
    sentStep: network == BullPaymentNetwork.bitcoin ? 2 : null,
  );
}

/// The headline the owner would show for [progress] in [phase].
String animationStatus(BullPaymentPhase phase, BullPaymentProgress progress) =>
    switch (phase) {
      BullPaymentPhase.initiated => 'Preparing',
      BullPaymentPhase.sending => progress.steps[progress.current ?? 0],
      BullPaymentPhase.success => progress.steps.last,
      BullPaymentPhase.failed => 'Something went wrong',
    };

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
  final skippedAt = network == BullPaymentNetwork.payjoin
      ? context.knobs.int.slider(
          label: 'skipped at (-1 = none)',
          initialValue: -1,
          min: -1,
          max: total - 1,
        )
      : -1;
  final refund = network == BullPaymentNetwork.boltz
      ? _pickOrNone(context, 'refund', BullPaymentRefund.values)
      : null;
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
      fraction: fraction,
      setupFault: setupFault,
      exchangeKind: kind,
      exchangeWallet: wallet,
      secret: secret,
      backup: backup,
    ),
  );
}

m.Widget _paymentLive(
  m.BuildContext context,
  List<BullPaymentNetwork> networks,
) {
  final live = _liveKnobs(context);
  final state = _paymentKnobs(context, networks);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 390,
      height: 780,
      child: _motion(
        context,
        live.reduced,
        AnimationLoop(
          knobs: live,
          builder: (key) => BullPaymentTransition(
            key: key,
            network: state.network,
            phase: state.phase,
            direction: state.direction,
            progress: state.progress,
            status: animationStatus(state.phase, state.progress),
            amount: const m.Text('0.0042 BTC'),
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

m.Widget _paymentFrameCase(
  m.BuildContext context,
  List<BullPaymentNetwork> networks,
) {
  final reduced = context.knobs.boolean(label: 'reduced motion');
  final elapsed = context.knobs.double.slider(
    label: 'time (s)',
    initialValue: 1,
    min: 0,
    max: 6,
    divisions: 120,
  );
  final state = _paymentKnobs(context, networks);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 420,
      child: animationPaymentFrame(state, elapsed, reduced: reduced),
    ),
  );
}

/// Every phase of [network] at a few instants, the steps of [state] applied
/// the way each phase implies them.
m.Widget animationPaymentStoryboard(AnimationPaymentState state) {
  const times = [0.0, .6, 1.2, 2.4];
  final network = state.network;
  final base = state.progress;
  return AnimationStoryboard(
    cards: [
      for (final phase in BullPaymentPhase.values)
        for (final time in times)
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
                setupFault: base.setup?.fault ?? false,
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
  BullPaymentNetwork.payjoin,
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
  name: 'Frame',
  type: BullPaymentTransition,
  path: '[Animations]/Payment',
)
m.Widget animationsPaymentFrame(m.BuildContext context) =>
    _paymentFrameCase(context, _paymentNetworks);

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
  name: 'Frame',
  type: BullPaymentTransition,
  path: '[Animations]/Ark',
)
m.Widget animationsArkFrame(m.BuildContext context) =>
    _paymentFrameCase(context, _arkNetworks);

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
  name: 'Frame',
  type: BullPaymentTransition,
  path: '[Animations]/Onboarding',
)
m.Widget animationsOnboardingFrame(m.BuildContext context) =>
    _paymentFrameCase(context, _onboardingNetworks);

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
  name: 'Frame',
  type: BullPaymentTransition,
  path: '[Animations]/Exchange',
)
m.Widget animationsExchangeFrame(m.BuildContext context) =>
    _paymentFrameCase(context, _exchangeNetworks);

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

@widgetbook.UseCase(
  name: 'Live',
  type: BullRecoverBullConnection,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsConnectionLive(m.BuildContext context) {
  final live = _liveKnobs(context);
  final state = _connectionKnobs(context);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 360,
      child: _motion(
        context,
        live.reduced,
        m.SingleChildScrollView(
          child: AnimationLoop(
            knobs: live,
            builder: (key) => BullRecoverBullConnection(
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
  name: 'Frame',
  type: BullRecoverBullConnection,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsConnectionFrame(m.BuildContext context) {
  final still = context.knobs.boolean(label: 'reduced motion');
  final search = context.knobs.double.slider(
    label: 'search time (s)',
    initialValue: 1,
    min: 0,
    max: 6,
    divisions: 120,
  );
  final terminal = context.knobs.double.slider(
    label: 'finale time (s)',
    initialValue: 0,
    min: 0,
    max: 2.35,
    divisions: 47,
  );
  final state = _connectionKnobs(context);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 420,
      child: animationConnectionFrame(
        state,
        search: search,
        terminal: terminal,
        still: still,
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

@widgetbook.UseCase(
  name: 'Live',
  type: BullRecoverBullVault,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsVaultLive(m.BuildContext context) {
  final state = _vaultKnobs(context);
  // A loop lasts the whole vault timeline of the chosen state.
  final instants = BullRecoverBullVaultPreview.keyInstants(
    state.flow,
    progress: state.progress,
    failure: state.failure,
    resume: state.resume,
  );
  final live = _liveKnobs(
    context,
    length: instants.isEmpty ? 6 : instants.last.at,
  );
  final steps = animationVaultSteps(state.flow);
  return _liveFrame(
    context,
    m.SizedBox(
      width: 360,
      child: _motion(
        context,
        live.reduced,
        m.SingleChildScrollView(
          child: AnimationLoop(
            knobs: live,
            builder: (key) => BullRecoverBullVault(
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
                  ? (
                      title: 'All done',
                      description: 'Every step was confirmed.',
                    )
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}

@widgetbook.UseCase(
  name: 'Frame',
  type: BullRecoverBullVault,
  path: '[Animations]/RecoverBull',
)
m.Widget animationsVaultFrame(m.BuildContext context) {
  final reduced = context.knobs.boolean(label: 'reduced motion');
  final at = context.knobs.double.slider(
    label: 'time (s)',
    initialValue: 3,
    min: 0,
    max: 12,
    divisions: 240,
  );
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
        reduced: reduced,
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
