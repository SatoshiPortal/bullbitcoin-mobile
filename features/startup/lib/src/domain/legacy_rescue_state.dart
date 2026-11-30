import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Which part of the terminal flow is on screen.
enum LegacyRescueStage {
  /// The first, untargeted read of the previous install's storage.
  admitting,

  /// The historical PIN gate.
  pinGate,

  /// The authorized, read-only backup view.
  backup,

  /// The store cannot be read or interpreted. Support and re-inspection only.
  terminal,
}

/// The two terminal classifications. Both tell the user not to uninstall and
/// to contact support; neither offers a confirmation or a deletion.
enum LegacyRescueTerminal { unreadable, ambiguous }

/// What the screen knows about one expected wallet.
enum LegacyRescueWalletStatus {
  /// Readable and closed.
  sealed,

  /// Its sealed viewer was rendered at least once in this authorized session.
  opened,

  /// Its stored secret could not be read.
  unreadable,
}

final class LegacyRescueWalletState {
  final LegacyRescueWalletRef wallet;

  /// 1-based display ordinal. Never an identity.
  final int number;

  final LegacyRescueWalletStatus status;

  const LegacyRescueWalletState({
    required this.wallet,
    required this.number,
    this.status = LegacyRescueWalletStatus.sealed,
  });

  String get id => wallet.id;

  bool get isOpened => status == LegacyRescueWalletStatus.opened;

  bool get isUnreadable => status == LegacyRescueWalletStatus.unreadable;
}

const Object _unset = Object();

/// The business state of the terminal legacy rescue.
///
/// It holds only safe values: opaque wallet ids, display ordinals, statuses,
/// counts and failure values. A [LegacyRescueSecret] never enters it; the
/// opened status records that a sealed viewer actually rendered, not that a
/// secret was merely read.
final class LegacyRescueState {
  final LegacyRescueStage stage;

  /// Set only with [LegacyRescueStage.terminal].
  final LegacyRescueTerminal? terminal;

  final bool pinRequired;

  /// The last PIN failure, displayed through its localized message. A locked
  /// budget carries the native remaining cooldown; a wrong PIN carries no
  /// attempt count because the native authorization does not disclose one.
  final LegacyRescueFailure? pinFailure;

  final bool pinChecking;

  final List<LegacyRescueWalletState> wallets;

  /// The authoritative annotations count, or `null` while unknown or after a
  /// capture failure. Only zero resolves the labels gate without a file.
  final int? labelCount;

  /// The adapter's opaque revision of the validated labels bytes, or `null`
  /// while unknown. A saved file and its readback are preserved only while a
  /// later capture keeps the same count *and* the same revision.
  final int? labelsRevision;

  final bool labelsSaved;
  final bool labelsVerified;
  final bool labelsLoading;
  final bool labelsSaving;
  final bool labelsVerifying;
  final LegacyRescueFailure? labelsFailure;

  /// The single whole-inventory attestation.
  final bool attested;

  /// Whether a physical re-inspection already answered in this view.
  final bool storageRechecked;

  /// Incremented when the authorized session ends. Widgets use it to reset
  /// local reveal state, and every asynchronous operation checks it.
  final int sessionEpoch;

  const LegacyRescueState({
    required this.stage,
    this.terminal,
    this.pinRequired = false,
    this.pinFailure,
    this.pinChecking = false,
    this.wallets = const [],
    this.labelCount,
    this.labelsRevision,
    this.labelsSaved = false,
    this.labelsVerified = false,
    this.labelsLoading = false,
    this.labelsSaving = false,
    this.labelsVerifying = false,
    this.labelsFailure,
    this.attested = false,
    this.storageRechecked = false,
    this.sessionEpoch = 0,
  });

  const LegacyRescueState.admitting()
    : this(stage: LegacyRescueStage.admitting);

  /// Every expected wallet's sealed viewer rendered at least once.
  bool get allExpectedWalletsOpened =>
      wallets.isNotEmpty && wallets.every((wallet) => wallet.isOpened);

  bool get anyWalletUnreadable => wallets.any((wallet) => wallet.isUnreadable);

  /// The single attestation is offered only once every expected wallet was
  /// read and its sealed viewer rendered. A wallet that cannot be read keeps
  /// it unavailable, without affecting the other wallets or the labels.
  bool get attestationAvailable =>
      stage == LegacyRescueStage.backup &&
      !anyWalletUnreadable &&
      allExpectedWalletsOpened;

  /// Zero labels needs no file; a non-zero count needs an exact readback.
  bool get labelsSatisfied => labelsVerified || labelCount == 0;

  /// Final instructions are derived from the gates only, never stored.
  bool get nextStepsUnlocked =>
      attested && attestationAvailable && labelsSatisfied;

  LegacyRescueWalletState? walletById(String id) {
    for (final wallet in wallets) {
      if (wallet.id == id) return wallet;
    }
    return null;
  }

  LegacyRescueState copyWith({
    LegacyRescueStage? stage,
    Object? terminal = _unset,
    bool? pinRequired,
    Object? pinFailure = _unset,
    bool? pinChecking,
    List<LegacyRescueWalletState>? wallets,
    Object? labelCount = _unset,
    Object? labelsRevision = _unset,
    bool? labelsSaved,
    bool? labelsVerified,
    bool? labelsLoading,
    bool? labelsSaving,
    bool? labelsVerifying,
    Object? labelsFailure = _unset,
    bool? attested,
    bool? storageRechecked,
    int? sessionEpoch,
  }) {
    return LegacyRescueState(
      stage: stage ?? this.stage,
      terminal: identical(terminal, _unset)
          ? this.terminal
          : terminal as LegacyRescueTerminal?,
      pinRequired: pinRequired ?? this.pinRequired,
      pinFailure: identical(pinFailure, _unset)
          ? this.pinFailure
          : pinFailure as LegacyRescueFailure?,
      pinChecking: pinChecking ?? this.pinChecking,
      wallets: wallets ?? this.wallets,
      labelCount: identical(labelCount, _unset)
          ? this.labelCount
          : labelCount as int?,
      labelsRevision: identical(labelsRevision, _unset)
          ? this.labelsRevision
          : labelsRevision as int?,
      labelsSaved: labelsSaved ?? this.labelsSaved,
      labelsVerified: labelsVerified ?? this.labelsVerified,
      labelsLoading: labelsLoading ?? this.labelsLoading,
      labelsSaving: labelsSaving ?? this.labelsSaving,
      labelsVerifying: labelsVerifying ?? this.labelsVerifying,
      labelsFailure: identical(labelsFailure, _unset)
          ? this.labelsFailure
          : labelsFailure as LegacyRescueFailure?,
      attested: attested ?? this.attested,
      storageRechecked: storageRechecked ?? this.storageRechecked,
      sessionEpoch: sessionEpoch ?? this.sessionEpoch,
    );
  }

  LegacyRescueState withWalletStatus(
    String id,
    LegacyRescueWalletStatus status,
  ) {
    return copyWith(
      wallets: [
        for (final wallet in wallets)
          if (wallet.id == id)
            LegacyRescueWalletState(
              wallet: wallet.wallet,
              number: wallet.number,
              status: status,
            )
          else
            wallet,
      ],
    );
  }

  /// The state after the authorized session ends: nothing stays open and the
  /// attestation must be given again.
  ///
  /// Labels are not protected by the historical PIN, so their count, a saved
  /// file, a verified readback and the result of an operation that is still in
  /// flight are session-independent and stay. Only the snapshot refresh is
  /// abandoned, because it belongs to the session that just ended.
  LegacyRescueState locked(int epoch) {
    final stage = pinRequired
        ? LegacyRescueStage.pinGate
        : LegacyRescueStage.backup;
    return copyWith(
      stage: stage,
      terminal: null,
      pinFailure: null,
      pinChecking: false,
      wallets: [
        for (final wallet in wallets)
          LegacyRescueWalletState(wallet: wallet.wallet, number: wallet.number),
      ],
      labelsLoading: false,
      labelsSaving: false,
      labelsVerifying: false,
      attested: false,
      storageRechecked: false,
      sessionEpoch: epoch,
    );
  }
}
