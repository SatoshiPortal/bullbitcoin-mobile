import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show listEquals;

import '../theme/payment_animation_palette.dart';

/// Neutral display observations. Producers own validation and failure handling.
sealed class BullSetupScene {
  const BullSetupScene();
  bool get fault;
}

enum BullSetupOwnerState {
  pending,
  inFlight,
  admitted,
  failed;

  bool get isAdmitted => this == admitted;
}

final class BullSetupOwner {
  final String id;
  final String label;
  final BullSetupOwnerState state;

  const BullSetupOwner({
    required this.id,
    required this.label,
    required this.state,
  });

  @override
  bool operator ==(Object other) =>
      other is BullSetupOwner &&
      id == other.id &&
      label == other.label &&
      state == other.state;

  @override
  int get hashCode => Object.hash(id, label, state);
}

enum BullSetupPhaseState { pending, active, done, failed }

final class BullSetupPhase {
  final String label;
  final BullSetupPhaseState state;
  final bool indeterminate;

  const BullSetupPhase({
    required this.label,
    required this.state,
    required this.indeterminate,
  });

  @override
  bool operator ==(Object other) =>
      other is BullSetupPhase &&
      label == other.label &&
      state == other.state &&
      indeterminate == other.indeterminate;

  @override
  int get hashCode => Object.hash(label, state, indeterminate);
}

/// Palette roles, independent of account identities or chain membership.
enum BullSetupAccent {
  orange,
  teal,
  yellow,
  blue,
  violet,
  pink;

  Color resolve(PaymentAnimationPalette palette) => switch (this) {
    orange => palette.bitcoin,
    teal => palette.liquid,
    yellow => palette.lightning,
    blue => palette.ark,
    violet => palette.boltz,
    pink => palette.payjoin,
  };
}

final class BullSetupAccount {
  final String id;
  final String label;
  final BullSetupAccent accent;
  final BullSetupAccountState state;

  const BullSetupAccount({
    required this.id,
    required this.label,
    required this.accent,
    required this.state,
  });

  @override
  bool operator ==(Object other) =>
      other is BullSetupAccount &&
      id == other.id &&
      label == other.label &&
      accent == other.accent &&
      state == other.state;

  @override
  int get hashCode => Object.hash(id, label, accent, state);
}

bool _unique(Iterable<String> ids) =>
    ids.every((id) => id.isNotEmpty) && ids.toSet().length == ids.length;

enum BullSetupArchFailure { centre, crown }

final class BullAppSetupScene extends BullSetupScene {
  final List<BullSetupOwner> owners;
  final List<BullSetupPhase> phases;
  final BullSetupArchFailure? failure;
  final String caption;

  BullAppSetupScene({
    required List<BullSetupOwner> owners,
    required List<BullSetupPhase> phases,
    this.failure,
    this.caption = '',
  }) : owners = List.unmodifiable(owners),
       phases = List.unmodifiable(phases),
       assert(
         _unique(owners.map((o) => o.id)),
         'Owner identities must be unique and nonempty.',
       );

  bool get valid => _unique(owners.map((o) => o.id));

  int get admitted => owners.where((o) => o.state.isAdmitted).length;

  int get focusedIndex => owners.indexWhere(
    (o) =>
        o.state == BullSetupOwnerState.failed ||
        o.state == BullSetupOwnerState.inFlight,
  );

  @override
  bool get fault =>
      !valid ||
      phases.any((p) => p.state == BullSetupPhaseState.failed) ||
      failure != null ||
      owners.any((o) => o.state == BullSetupOwnerState.failed);

  Object get _fields => (failure, caption);

  @override
  bool operator ==(Object other) =>
      other is BullAppSetupScene &&
      _fields == other._fields &&
      listEquals(owners, other.owners) &&
      listEquals(phases, other.phases);

  @override
  int get hashCode =>
      Object.hash(_fields, Object.hashAll(owners), Object.hashAll(phases));
}

enum BullSetupAccountState {
  absent,
  creating,
  ready,
  failed;

  bool get available => this == ready;
}

enum BullSetupBackupState { none, active, done, failed }

enum BullSetupSecretState { absent, ghost, resolved, failed }

final class BullWalletSetupScene extends BullSetupScene {
  final List<BullSetupAccount> accounts;
  final BullSetupSecretState secretState;
  final BullSetupBackupState backup;
  final String walletLabel;
  final String backupLabel;

  BullWalletSetupScene({
    required List<BullSetupAccount> accounts,
    required this.secretState,
    required this.backup,
    required this.walletLabel,
    required this.backupLabel,
  }) : accounts = List.unmodifiable(accounts),
       assert(accounts.isNotEmpty, 'At least one account is required.'),
       assert(
         _unique(accounts.map((a) => a.id)),
         'Account identities must be unique and nonempty.',
       );

  bool get valid => accounts.isNotEmpty && _unique(accounts.map((a) => a.id));

  bool get wallet => valid && accounts.every((a) => a.state.available);

  bool get secret => secretState == BullSetupSecretState.resolved;

  @override
  bool get fault =>
      !valid ||
      accounts.any((a) => a.state == BullSetupAccountState.failed) ||
      secretState == BullSetupSecretState.failed ||
      backup == BullSetupBackupState.failed;

  Object get _fields => (secretState, backup, walletLabel, backupLabel);

  @override
  bool operator ==(Object other) =>
      other is BullWalletSetupScene &&
      _fields == other._fields &&
      listEquals(accounts, other.accounts);

  @override
  int get hashCode => Object.hash(_fields, Object.hashAll(accounts));
}

/// Which way the value travels relative to this device.
///
/// Outgoing scenes move away from the user (up and out); incoming scenes play
/// the same diagram mirrored so the value travels down toward the user.
enum BullPaymentDirection { outgoing, incoming }

/// State of the refund of a failed Boltz swap whose funds return to the
/// source: [available] while the refund can still be broadcast, [done] once
/// the refund transaction exists.
enum BullPaymentRefund { available, done }

/// How the status the payment is currently in reads.
///
/// [active]: work is in progress. [broadcast]: a transaction is on the network
/// and waits for its confirmation. [held]: the outcome is uncertain or the
/// payment waits on something else; neither progressing nor failed.
enum BullPaymentStepState { active, broadcast, held }

/// The statuses of one payment, in order, supplied by its owner.
///
/// One step is one status the caller can actually observe (for example a
/// broadcast transaction, then its confirmation). The payment is in step
/// [completed]; it is complete only once the last status is reached, which
/// the owner reports through the success phase. The kit never advances a
/// step on a timer.
final class BullPaymentProgress {
  /// Translated, short labels in protocol order.
  final List<String> steps;

  /// Number of statuses already behind the payment, from 0 to
  /// `steps.length`: the index of the status it is in.
  final int completed;
  final BullSetupScene? setup;

  /// How the current status reads.
  final BullPaymentStepState currentState;

  /// Index of a step that failed, if any. Steps after it are not reached.
  final int? failedAt;

  /// Index of a step the protocol bypassed without failing the payment (for
  /// example a Payjoin whose original transaction was broadcast instead).
  final int? skippedAt;

  /// Refund of a failed swap; drawn as a return trace to the source.
  final BullPaymentRefund? refund;

  /// Observed progress, from 0 to 1, of the awaited step (for example the
  /// share of an exit's timelock already elapsed). Null means the step is
  /// awaited with no measurable progress: scenes show an indeterminate pulse.
  /// Real data only, never an estimate from the clock.
  final double? currentFraction;

  /// Observed broadcast or detection milestone for a direct on-chain payment.
  /// Omit this for flows which only borrow the on-chain diagram.
  final int? sentStep;

  BullPaymentProgress({
    required List<String> steps,
    required this.completed,
    this.setup,
    this.currentState = BullPaymentStepState.active,
    this.failedAt,
    this.skippedAt,
    this.refund,
    this.currentFraction,
    this.sentStep,
  }) : steps = List.unmodifiable(steps),
       assert(steps.isNotEmpty),
       assert(sentStep == null || (sentStep >= 0 && sentStep < steps.length)),
       assert(completed >= 0 && completed <= steps.length),
       assert(failedAt == null || (failedAt >= 0 && failedAt < steps.length)),
       assert(
         skippedAt == null || (skippedAt >= 0 && skippedAt < steps.length),
       ),
       assert(
         currentFraction == null ||
             (currentFraction >= 0 && currentFraction <= 1),
       );

  int get total => steps.length;

  int get remaining => total - completed;

  bool get isComplete => completed == total;

  /// The step currently awaited, or null when every step is complete.
  int? get current => isComplete ? null : completed;

  bool get hasReachedSent {
    final step = sentStep;
    return step != null &&
        failedAt == null &&
        skippedAt == null &&
        currentState != BullPaymentStepState.held &&
        (completed > step ||
            completed == step &&
                currentState == BullPaymentStepState.broadcast);
  }

  @override
  bool operator ==(Object other) =>
      other is BullPaymentProgress &&
      other.setup == setup &&
      other.completed == completed &&
      other.currentState == currentState &&
      other.failedAt == failedAt &&
      other.skippedAt == skippedAt &&
      other.refund == refund &&
      other.currentFraction == currentFraction &&
      other.sentStep == sentStep &&
      _sameSteps(other.steps, steps);

  @override
  int get hashCode => Object.hash(
    setup,
    completed,
    currentState,
    failedAt,
    skippedAt,
    refund,
    sentStep,
    Object.hashAll(steps),
  );

  static bool _sameSteps(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
