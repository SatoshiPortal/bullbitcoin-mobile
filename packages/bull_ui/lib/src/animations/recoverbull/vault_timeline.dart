/// Which RecoverBull operation the scene narrates.
enum BullVaultFlow {
  /// Six steps: vault key, encrypted vault, vault saved, encryption key, vault key encrypted, vault key saved.
  create,

  /// Six steps, key first: encryption key, vault key fetched, vault key decrypted, vault fetched, vault decrypted, wallet recovered.
  recover,

  /// Same six steps as recover; the last one verifies and the phrase card dissolves instead of staying.
  test,

  /// Act 1 of recover only (3 steps): encryption key, vault key fetched, vault key decrypted. Used to reveal the vault key.
  revealKey,

  /// Act 2 of recover only (3 steps): vault fetched, vault decrypted, wallet recovered. The user typed the vault key.
  unlockWithKey,

  /// Act 2 of test only (3 steps), ending like test.
  verifyWithKey,
}

/// What the real work has confirmed so far, reported by the owner. Monotonic.
enum BullVaultProgress {
  /// Nothing confirmed yet.
  working,

  /// The key server answered with the vault key (recover, test, revealKey).
  keyReady,

  /// Terminal: the vault was decrypted but the owner needs the user before importing (BIP39 passphrase).
  /// The scene plays through "vault decrypted" and finishes there, without the last step.
  vaultOpened,

  /// Terminal: everything succeeded.
  done,
}

/// Where a failure is drawn.
enum BullVaultFailure {
  /// The key server could not be reached or refused.
  /// Create: at the last step, server tile red.
  /// Recover, test and revealKey: at "vault key fetched", the request comes back red.
  keyServer,

  /// The key server refused the password (recover family, at "vault key fetched", red cross badge).
  wrongPassword,

  /// The key server locks the user out for a while (hatched red plate on the server lane, no badge).
  rateLimited,

  /// Create only: the vault file could not be written to the user's storage.
  /// The rail marks "vault saved" and the storage tile turns red at the last step.
  storage,

  /// The vault would not decrypt (at "vault decrypted").
  decrypt,

  /// Anything else: frozen at the step currently gated, generic red failure.
  other,
}

/// How a rail node or progress segment is drawn.
enum VaultNodeState { done, current, failed, later }

/// How the scene ended, if it did.
enum VaultTerminal {
  /// Still playing or waiting on a gate.
  none,

  /// Everything succeeded.
  success,

  /// The vault was opened and the scene stops before the last step.
  opened,

  /// A failure pose, frozen.
  failure,
}

/// [skip] is a step the failure proves never happened, drawn as not done.
typedef _Plan = ({int step, double at, int? mark, int? skip, bool badge});

/// A snapshot of what the painter draws.
class VaultScene {
  final BullVaultFlow flow;

  /// Narrative time in the authored full flow, in seconds.
  final double tc;

  /// Real seconds since the scene appeared: phase of every looping detail.
  final double clock;

  /// Seconds since the terminal pose was reached.
  final double since;

  /// Waiting on a gate the owner has not confirmed.
  final bool held;
  final VaultTerminal terminal;

  /// The failure pose to draw; `other` is the generic one.
  final BullVaultFailure? failure;

  /// Whether the failure draws a red cross badge and a red frame corner.
  final bool badge;

  /// Step shown by the playhead, in the authored full flow.
  final int step;

  /// One state per step of the flow.
  final List<VaultNodeState> nodes;

  /// Start of each step of the authored full flow, in seconds.
  final List<double> starts;

  /// Index, in the authored flow, of the first step this flow plays.
  final int first;

  const VaultScene({
    required this.flow,
    required this.tc,
    required this.clock,
    required this.since,
    required this.held,
    required this.terminal,
    required this.failure,
    required this.badge,
    required this.step,
    required this.nodes,
    required this.starts,
    required this.first,
  });

  /// Whether the flow ends on its vault being locked.
  bool get locks => flow == .create || flow == .test || flow == .verifyWithKey;

  /// When the success lands, in seconds after the end: on the click of the
  /// lock, if there is one.
  double get landsAt => locks ? .55 : 0;

  bool get landed => terminal == .success && since >= landsAt;
}

class _Timing {
  final List<double> starts;
  final double end;
  final Map<int, double> stills;

  /// The playhead waits here for the last confirmation.
  final double finalGate;

  const _Timing(this.starts, this.end, this.stills, this.finalGate);
}

const _createTiming = _Timing(
  [0, 1.9, 3.6, 5.2, 7.1, 9.1],
  10.9,
  {2: 3.6 + .75, 5: 9.1 + .8},
  10.1,
);
const _recoverTiming = _Timing(
  [0, 1.8, 3.6, 5.2, 6.9, 8.6],
  10.4,
  {5: 8.6 + .85},
  8.6 + .1,
);

/// "Vault key fetched": the request has arrived and waits for the answer.
const _keyGate = 1.8 + .7;

typedef _Goal = ({
  double limit,
  VaultTerminal reach,
  _Plan? plan,
  BullVaultFailure? failure,
});

/// Maps what the owner confirmed and the time elapsed to the playhead of the
/// narrative.
/// The playhead plays at real speed, never jumps, never rewinds and never
/// passes a gate the owner has not confirmed.
class VaultTimeline {
  static const successSettle = 1.0;

  /// A restore leaves its page by itself: its status needs time to be read.
  static const restoredSettle = 1.6;
  static const failureSettle = .9;

  final BullVaultFlow flow;
  double playhead;
  double clock = 0;
  double since = 0;
  bool held = false;
  VaultTerminal terminal = VaultTerminal.none;
  BullVaultFailure? _failure;
  bool _badge = false;
  int _mark = 0;
  bool _explicitMark = false;
  int? _skip;

  /// Where the playhead starts: [begin], or the final gate when resuming.
  final double start;

  /// [resume] starts at the final gate, every earlier step already done: the
  /// owner only retries the last confirmation (create: the storage write).
  VaultTimeline(this.flow, {bool resume = false})
    : start = _startOf(flow, resume),
      playhead = _startOf(flow, resume);

  static double _startOf(BullVaultFlow flow, bool resume) =>
      resume ? _timing(flow).finalGate : _timing(flow).starts[_first(flow)];

  static _Timing _timing(BullVaultFlow flow) =>
      flow == .create ? _createTiming : _recoverTiming;
  static int _first(BullVaultFlow flow) =>
      flow == .unlockWithKey || flow == .verifyWithKey ? 3 : 0;

  List<double> get starts => _timing(flow).starts;

  /// Index, in the authored flow, of the first step this flow plays.
  int get first => _first(flow);

  /// Number of steps shown by the flow.
  int get count => switch (flow) {
    BullVaultFlow.create || BullVaultFlow.recover || BullVaultFlow.test => 6,
    _ => 3,
  };

  double get begin => starts[first];
  double get end => flow == .revealKey ? starts[3] : _timing(flow).end;
  bool get isCreate => flow == .create;
  bool get isRestore => flow == .recover || flow == .unlockWithKey;
  bool get isTest => flow == .test || flow == .verifyWithKey;
  bool get _hasKeyGate => first == 0 && !isCreate;
  bool get _hasVaultOpened => !isCreate && flow != .revealKey;

  /// Step of the authored flow at narrative time [tc].
  int stepAt(double tc) {
    var step = 0;
    for (var i = 0; i < starts.length; i++) {
      if (tc >= starts[i]) step = i;
    }
    return step;
  }

  /// Step shown by the captions, from 0 to [count] - 1.
  int get step {
    final global = switch (terminal) {
      VaultTerminal.failure => _mark,
      VaultTerminal.success => first + count - 1,
      _ => stepAt(playhead),
    };
    return (global - first).clamp(0, count - 1);
  }

  bool get settled => switch (terminal) {
    VaultTerminal.none => false,
    VaultTerminal.success =>
      since >= (isRestore ? restoredSettle : successSettle),
    VaultTerminal.failure => since >= failureSettle,
    VaultTerminal.opened => true,
  };

  _Plan? _planFor(BullVaultFailure failure) {
    final s = starts;
    if (isCreate) {
      return switch (failure) {
        BullVaultFailure.keyServer => (
          step: 5,
          at: s[5] + .65,
          mark: null,
          // The vault is written only after the key server stored the
          // vault key: nothing reached the storage.
          skip: 2,
          badge: true,
        ),
        BullVaultFailure.storage => (
          step: 5,
          at: s[5] + 1.6,
          mark: 2,
          skip: null,
          badge: false,
        ),
        _ => null,
      };
    }
    return switch (failure) {
      BullVaultFailure.wrongPassword || BullVaultFailure.keyServer
          when first == 0 =>
        (step: 1, at: s[1] + .7, mark: null, skip: null, badge: true),
      BullVaultFailure.rateLimited when first == 0 => (
        step: 1,
        at: s[1] + .7,
        mark: null,
        skip: null,
        badge: false,
      ),
      BullVaultFailure.decrypt when flow != .revealKey => (
        step: 4,
        at: s[4] + .65,
        mark: null,
        skip: null,
        badge: true,
      ),
      _ => null,
    };
  }

  _Goal _goal(BullVaultProgress progress, BullVaultFailure? failure) {
    if (failure != null) {
      final plan = _planFor(failure);
      return (
        limit: plan?.at ?? playhead,
        reach: .failure,
        plan: plan,
        failure: failure,
      );
    }
    if (progress == .done ||
        flow == .revealKey &&
            progress.index >= BullVaultProgress.keyReady.index) {
      return (limit: end, reach: .success, plan: null, failure: null);
    }
    if (_hasVaultOpened && progress == .vaultOpened) {
      return (limit: starts[5], reach: .opened, plan: null, failure: null);
    }
    final gate = _hasKeyGate && progress == .working
        ? _keyGate
        : _timing(flow).finalGate;
    return (limit: gate, reach: .none, plan: null, failure: null);
  }

  void _reach(_Goal goal, {required bool late}) {
    terminal = goal.reach;
    since = 0;
    held = false;
    _skip = null;
    if (goal.reach != .failure) return;
    final plan = goal.plan;
    _failure = plan == null || late ? .other : goal.failure;
    _badge = plan?.badge ?? true;
    _mark = plan == null ? stepAt(playhead) : plan.mark ?? plan.step;
    _explicitMark = plan?.mark != null;
    _skip = plan?.skip;
  }

  /// Moves the scene forward by [dt] seconds.
  void advance(
    double dt,
    BullVaultProgress progress,
    BullVaultFailure? failure,
  ) {
    clock += dt;
    if (terminal != .none) {
      since += dt;
      return;
    }
    final goal = _goal(progress, failure);
    final target = playhead + dt;
    if (goal.limit <= playhead + 1e-9 || target >= goal.limit) {
      final late = goal.limit < playhead - 1e-9;
      if (!late) playhead = goal.limit;
      if (goal.reach == .none) {
        held = true;
      } else {
        _reach(goal, late: late);
      }
    } else {
      playhead = target;
      held = false;
    }
  }

  /// Jumps to the still pose of the furthest step the owner allows
  /// (reduced motion).
  void settle(BullVaultProgress progress, BullVaultFailure? failure) {
    terminal = .none;
    held = false;
    playhead = start;
    final goal = _goal(progress, failure);
    if (goal.reach == .none) {
      final step = stepAt(goal.limit - 1e-6);
      final timing = _timing(flow);
      final still = timing.stills[step] ?? starts[step + 1] - .05;
      playhead = still < start
          ? start
          : still < goal.limit
          ? still
          : goal.limit;
      since = 0;
    } else {
      playhead = goal.plan?.at ?? goal.limit;
      _reach(goal, late: false);
      since = goal.reach == .failure ? 1.5 : 10;
    }
    clock = playhead;
  }

  VaultScene get scene => VaultScene(
    flow: flow,
    tc: playhead,
    clock: clock,
    since: since,
    held: held,
    terminal: terminal,
    failure: terminal == .failure ? _failure : null,
    badge: _badge,
    step: stepAt(playhead),
    nodes: nodes,
    starts: starts,
    first: first,
  );

  /// One state per step of the flow.
  List<VaultNodeState> get nodes => [
    for (var i = 0; i < count; i++) _node(first + i),
  ];

  VaultNodeState _node(int global) {
    final current = stepAt(playhead);
    return switch (terminal) {
      VaultTerminal.success => .done,
      VaultTerminal.opened => global < 5 ? .done : .later,
      VaultTerminal.failure =>
        global == _mark
            ? .failed
            : global == _skip
            ? .later
            : _explicitMark || global < _mark
            ? .done
            : .later,
      VaultTerminal.none =>
        global < current
            ? .done
            : global == current
            ? .current
            : .later,
    };
  }
}
