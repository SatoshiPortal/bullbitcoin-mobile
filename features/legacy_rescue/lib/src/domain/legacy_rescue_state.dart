import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';

/// Which part of the terminal flow is on screen.
enum LegacyRescueStage {
  /// The classification and preparation of the previous install's storage,
  /// including the automatic reveal of a store that has no PIN.
  admitting,

  /// The historical PIN gate.
  pinGate,

  /// The recovery phrases, each behind its own show action.
  backup,

  /// The store cannot be read or interpreted. The two safety sentences and the
  /// support action only.
  terminal,
}

/// The business state of the terminal rescue.
///
/// It holds the PIN requirement, its cooldown, failure values and the sealed
/// handles a reveal returned. A handle contains its words in memory but has no
/// getter for them: only the sealed view may paint them, behind the cards' own
/// local show state.
///
/// The handles are retained only for this bounded foreground session so each
/// card can hide and show independently. This is not a long-lived bloc or
/// singleton cache: [locked] drops them, and leaving the screen revokes the
/// native rescue that produced them.
final class LegacyRescueState {
  final LegacyRescueStage stage;

  /// Whether the historical PIN is required. Known only once the store was
  /// admitted.
  final bool pinRequired;

  /// The last PIN failure, displayed through its localized message. A locked
  /// budget carries the reader's remaining cooldown; a wrong PIN carries no
  /// attempt count because the comparison does not disclose one.
  final LegacyRescueFailure? pinFailure;

  final bool pinChecking;

  /// The phrases an accepted PIN revealed, in display order. Empty before the
  /// reveal and after the session ends.
  final List<LegacyRescuePhrase> phrases;

  /// Incremented when the session ends. It resets the PIN widget's own digits
  /// and every card's local reveal state, and invalidates a result that settles
  /// after the lock.
  final int sessionEpoch;

  const LegacyRescueState({
    required this.stage,
    this.pinRequired = false,
    this.pinFailure,
    this.pinChecking = false,
    this.phrases = const [],
    this.sessionEpoch = 0,
  });

  const LegacyRescueState.admitting()
    : this(stage: LegacyRescueStage.admitting);

  /// The state after the session ends: no phrase stays painted and no PIN
  /// failure outlives the screen it belonged to.
  LegacyRescueState locked(int epoch) => LegacyRescueState(
    stage: LegacyRescueStage.admitting,
    sessionEpoch: epoch,
  );

  LegacyRescueState copyWith({
    LegacyRescueStage? stage,
    bool? pinRequired,
    Object? pinFailure = _unset,
    bool? pinChecking,
    List<LegacyRescuePhrase>? phrases,
    int? sessionEpoch,
  }) {
    return LegacyRescueState(
      stage: stage ?? this.stage,
      pinRequired: pinRequired ?? this.pinRequired,
      pinFailure: identical(pinFailure, _unset)
          ? this.pinFailure
          : pinFailure as LegacyRescueFailure?,
      pinChecking: pinChecking ?? this.pinChecking,
      phrases: phrases ?? this.phrases,
      sessionEpoch: sessionEpoch ?? this.sessionEpoch,
    );
  }
}

const Object _unset = Object();
