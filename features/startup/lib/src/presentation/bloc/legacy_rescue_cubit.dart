import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';
import 'package:startup/src/domain/legacy_rescue_state.dart';
import 'package:startup/src/domain/usecases/authorize_legacy_rescue_pin_usecase.dart';
import 'package:startup/src/domain/usecases/inspect_legacy_rescue_usecase.dart';
import 'package:startup/src/domain/usecases/read_legacy_labels_snapshot_usecase.dart';
import 'package:startup/src/domain/usecases/read_legacy_rescue_secret_usecase.dart';
import 'package:startup/src/domain/usecases/release_legacy_rescue_usecase.dart';
import 'package:startup/src/domain/usecases/save_legacy_labels_usecase.dart';
import 'package:startup/src/domain/usecases/verify_legacy_labels_usecase.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Thin orchestrator of the terminal legacy rescue.
///
/// It owns no gate logic: the gates are derived by [LegacyRescueState], and
/// every external read goes through a use case. It does own the session
/// boundary: the epoch that makes a stale read unable to open anything, the
/// opened set that a viewer render completes, and the cleanup that ends an
/// authorized session on background — the first admission included, which a
/// lock revokes so it never prepares the store in the background, and which
/// [resume] attempts again once.
final class LegacyRescueCubit extends Cubit<LegacyRescueState> {
  final InspectLegacyRescueUsecase _inspect;
  final AuthorizeLegacyRescuePinUsecase _authorizePin;
  final ReadLegacyRescueSecretUsecase _readSecret;
  final ReleaseLegacyRescueUsecase _release;
  final ReadLegacyLabelsSnapshotUsecase _readLabelsSnapshot;
  final SaveLegacyLabelsUsecase _saveLabels;
  final VerifyLegacyLabelsUsecase _verifyLabels;

  int _sessionEpoch = 0;
  int _inspectionCall = 0;

  /// Guards the snapshot capture. A lock cancels it: the session ended and the
  /// next authorization captures again.
  int _labelsCall = 0;

  /// Guards the save/verify proof operations. A lock must not cancel them —
  /// labels are not protected by the historical PIN and the file picker
  /// backgrounds the app — but a newer operation, a terminal state or closing
  /// the cubit still wins.
  int _labelsProofCall = 0;
  final Set<String> _readWalletIds = {};
  bool _inspecting = false;

  /// Whether a [start] attempt is suspended in the adapter. A second attempt
  /// would submit a second admission to the one engine this screen owns.
  bool _admitting = false;

  /// Whether a lock ended the admission attempt before it answered. Nothing is
  /// admitted again until the app is back in the foreground.
  bool _admissionInvalidated = false;

  /// Whether a resume was observed while the attempt a lock ended was still in
  /// flight: that attempt's answer is discarded and the next one starts at
  /// once, instead of waiting for a second resume.
  bool _resumePending = false;

  LegacyRescueCubit({
    required this._inspect,
    required this._authorizePin,
    required this._readSecret,
    required this._release,
    required this._readLabelsSnapshot,
    required this._saveLabels,
    required this._verifyLabels,
  }) : super(const LegacyRescueState.admitting());

  /// First read of the previous install's storage.
  ///
  /// The shell routes a not-applicable store away before mounting the screen;
  /// if it still arrives here, it fails closed to the ambiguous terminal
  /// state rather than offering a restore or an uninstall instruction.
  ///
  /// An admission only runs in the foreground. A lock that lands while this
  /// attempt is suspended in the native inspection revokes it and marks it
  /// invalidated; [resume] then attempts it again, exactly once more, because
  /// the inspection still ends at a preparation that reads the historical PIN
  /// state and initializes its persistent attempt budget.
  Future<void> start() async {
    if (isClosed || _admitting) return;
    _admitting = true;
    try {
      while (true) {
        if (isClosed || state.stage != LegacyRescueStage.admitting) return;
        if (_admissionInvalidated) {
          if (!_resumePending) return;
          _resumePending = false;
          _admissionInvalidated = false;
        }
        final epoch = _sessionEpoch;
        final result = await _inspect.execute();
        if (isClosed) return;
        if (epoch != _sessionEpoch) {
          // A lock ended this attempt while its classification was suspended.
          // Its answer is not this session's; the loop only attempts again
          // once a resume was actually observed.
          continue;
        }
        switch (result) {
          case Err(:final failure):
            await _enterTerminal(_terminalFor(failure), rechecked: false);
          case Ok(:final value):
            switch (value) {
              case final LegacyRescueReady ready:
                emit(_readyState(ready));
                if (!ready.pinRequired) await _loadLabels();
              case LegacyRescueBlocked(:final cause):
                await _enterTerminal(
                  cause == LegacyRescueBlockedCause.storeMissing
                      ? LegacyRescueTerminal.unreadable
                      : LegacyRescueTerminal.ambiguous,
                  rechecked: false,
                );
              case LegacyRescueNotApplicable():
                await _enterTerminal(
                  LegacyRescueTerminal.ambiguous,
                  rechecked: false,
                );
            }
        }
        return;
      }
    } finally {
      _admitting = false;
    }
  }

  /// Submits the historical PIN. The value is passed to the use case and is
  /// never stored, emitted or logged.
  Future<void> submitPin(String pin) async {
    if (isClosed ||
        state.stage != LegacyRescueStage.pinGate ||
        state.pinChecking) {
      return;
    }
    final epoch = _sessionEpoch;
    emit(state.copyWith(pinChecking: true, pinFailure: null));
    final result = await _authorizePin.execute(pin);
    if (isClosed || epoch != _sessionEpoch) return;
    switch (result) {
      case Ok():
        emit(
          state.copyWith(
            stage: LegacyRescueStage.backup,
            pinChecking: false,
            pinFailure: null,
            wallets: [
              for (final wallet in state.wallets)
                LegacyRescueWalletState(
                  wallet: wallet.wallet,
                  number: wallet.number,
                  recovery: wallet.recovery,
                ),
            ],
          ),
        );
        await _loadLabels();
      case Err(:final failure):
        emit(state.copyWith(pinChecking: false, pinFailure: failure));
    }
  }

  /// Physically re-inspects the store without opening anything.
  ///
  /// An unchanged inventory preserves the opened statuses, the attestation and
  /// a verified labels file; a changed one fails closed. A retry that lands
  /// after a newer attempt, or after the session ended, is ignored.
  Future<void> checkStorageAgain() async {
    if (isClosed || _inspecting) return;
    _inspecting = true;
    final epoch = _sessionEpoch;
    final call = ++_inspectionCall;
    try {
      final result = await _inspect.execute();
      if (isClosed || epoch != _sessionEpoch || call != _inspectionCall) {
        return;
      }
      final wasBackup = state.stage == LegacyRescueStage.backup;
      switch (result) {
        case Err(:final failure):
          await _enterTerminal(_terminalFor(failure), rechecked: true);
        case Ok(:final value):
          switch (value) {
            case final LegacyRescueReady ready:
              if (!wasBackup) {
                emit(_readyState(ready));
                if (!ready.pinRequired) await _loadLabels();
              } else if (!_sameInventory(ready)) {
                // A different expected inventory is not the one the session
                // was authorized for. Fail closed rather than reinterpreting.
                await _enterTerminal(
                  LegacyRescueTerminal.ambiguous,
                  rechecked: false,
                );
              } else {
                emit(_withEntryReadability(ready));
                await _recheckLabels();
              }
            case LegacyRescueBlocked(:final cause):
              await _enterTerminal(
                cause == LegacyRescueBlockedCause.storeMissing
                    ? LegacyRescueTerminal.unreadable
                    : LegacyRescueTerminal.ambiguous,
                rechecked: true,
              );
            case LegacyRescueNotApplicable():
              await _enterTerminal(
                LegacyRescueTerminal.ambiguous,
                rechecked: true,
              );
          }
      }
    } finally {
      _inspecting = false;
    }
  }

  /// The epoch of the session a request belongs to.
  ///
  /// A widget that must wait before it can act — the screen acquires capture
  /// protection before it reveals a wallet — captures this value at the touch
  /// and hands it back to [readWalletSecret]. A lock that lands during that
  /// wait advances the epoch, and the request is then refused instead of
  /// reaching the adapter with the newer one.
  int get sessionEpoch => _sessionEpoch;

  /// Reads one wallet's secret after authorization.
  ///
  /// The handle is returned to the widget that asked for it and never enters
  /// [LegacyRescueState]. A result from a session that ended while the read
  /// was in flight is discarded.
  ///
  /// [expectedEpoch] is the session the caller started in. When it no longer
  /// matches, the request is refused here, before any adapter call: a reveal
  /// that waited through a lock must not reopen, authorize or read the store.
  @useResult
  Future<Result<LegacyRescueSecret, LegacyRescueFailure>> readWalletSecret(
    LegacyRescueWalletRef wallet, {
    int? expectedEpoch,
  }) async {
    if (isClosed || state.stage != LegacyRescueStage.backup) {
      return const Err(LegacyRescueUnexpectedFailure());
    }
    final epoch = _sessionEpoch;
    if (expectedEpoch != null && expectedEpoch != epoch) {
      return const Err(LegacyRescueUnexpectedFailure());
    }
    final result = await _readSecret.execute(wallet);
    if (isClosed || epoch != _sessionEpoch) {
      return const Err(LegacyRescueUnexpectedFailure());
    }
    switch (result) {
      case Ok(:final value):
        _readWalletIds.add(wallet.id);
        // The authorized read is where a safe recovery kind becomes known.
        // Raw bytes stay viewable, but the state records them so the final
        // instructions never claim a restore path this app cannot prove.
        final current = state.walletById(wallet.id);
        if (current != null && current.recovery != value.recovery) {
          emit(state.withWalletRecovery(wallet.id, value.recovery));
        }
        // A successful retry makes the wallet readable again, still closed: a
        // recovered secret is not an opening until its viewer renders.
        if (state.walletById(wallet.id)?.isUnreadable ?? false) {
          emit(
            state.withWalletStatus(wallet.id, LegacyRescueWalletStatus.sealed),
          );
        }
        return Ok(value);
      case Err(:final failure):
        final storeTerminal = _storeFailureTerminal(failure);
        if (storeTerminal != null) {
          // A store-level failure is not one wallet's problem: the inventory
          // itself is no longer trustworthy. The single terminal transition
          // ends the session, revokes the native grant and bumps the epoch so a
          // read still in flight can neither paint nor reopen anything.
          await _enterTerminal(storeTerminal, rechecked: false);
          return Err(failure);
        }
        if (failure is LegacyRescueSecretUnreadableFailure) {
          // Whatever this wallet was before, it can no longer be read now. A
          // previously opened one closes too: the attestation covered a phrase
          // that is no longer available.
          final current = state.walletById(wallet.id);
          if (current != null && !current.isUnreadable) {
            emit(
              state.withWalletStatus(
                wallet.id,
                LegacyRescueWalletStatus.unreadable,
              ),
            );
          }
        }
        return Err(failure);
    }
  }

  /// Completes the opening of one wallet after its sealed viewer rendered.
  ///
  /// A read alone never opens a wallet: only a viewer that actually mounted in
  /// this authorized session counts towards the whole-inventory attestation.
  void markWalletOpened(String walletId) {
    if (isClosed || state.stage != LegacyRescueStage.backup) return;
    if (!_readWalletIds.contains(walletId)) return;
    final wallet = state.walletById(walletId);
    if (wallet == null || wallet.isOpened || wallet.isUnreadable) return;
    emit(state.withWalletStatus(walletId, LegacyRescueWalletStatus.opened));
  }

  void setAttested(bool value) {
    if (isClosed) return;
    if (value && !state.attestationAvailable) return;
    if (state.attested == value) return;
    emit(state.copyWith(attested: value));
  }

  /// Saves the labels file. Separate from verification by design.
  Future<void> saveLabels() async {
    final count = state.labelCount;
    final revision = state.labelsRevision;
    if (isClosed ||
        state.stage != LegacyRescueStage.backup ||
        count == null ||
        count == 0 ||
        revision == null ||
        state.labelsLoading ||
        state.labelsSaving ||
        state.labelsVerifying) {
      return;
    }
    final call = ++_labelsProofCall;
    // The package invalidates its internal proof when the save starts, so the
    // UI proof goes away with it: a cancelled or failed save can never leave an
    // earlier success on screen.
    emit(
      state.copyWith(
        labelsSaving: true,
        labelsSavedRevision: null,
        labelsVerifiedRevision: null,
        labelsFailure: null,
      ),
    );
    final result = await _saveLabels.execute();
    if (isClosed || call != _labelsProofCall) return;
    if (state.labelsRevision != revision) {
      // A capture replaced the snapshot while the picker was open. The file
      // this save produced belongs to bytes that are no longer current, so it
      // is never recorded as proof for the new revision.
      emit(
        state.copyWith(
          labelsSaving: false,
          labelsFailure: const LegacyRescueLabelsOutdatedFailure(),
        ),
      );
      return;
    }
    switch (result) {
      case Ok():
        emit(
          state.copyWith(
            labelsSaving: false,
            labelsSavedRevision: revision,
            labelsVerifiedRevision: null,
            labelsFailure: null,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            labelsSaving: false,
            labelsSavedRevision: null,
            labelsVerifiedRevision: null,
            labelsFailure: failure,
          ),
        );
    }
  }

  /// Reselects the saved labels file and proves a byte-identical readback.
  Future<void> verifyLabels() async {
    final revision = state.labelsRevision;
    if (isClosed ||
        state.stage != LegacyRescueStage.backup ||
        revision == null ||
        !state.labelsSaved ||
        state.labelsLoading ||
        state.labelsSaving ||
        state.labelsVerifying) {
      return;
    }
    final call = ++_labelsProofCall;
    // A readback proves nothing until it succeeds: the previous proof is
    // dropped at start, so a wrong or cancelled file cannot keep it alive.
    emit(
      state.copyWith(
        labelsVerifying: true,
        labelsVerifiedRevision: null,
        labelsFailure: null,
      ),
    );
    final result = await _verifyLabels.execute();
    if (isClosed || call != _labelsProofCall) return;
    if (state.labelsRevision != revision) {
      // The snapshot changed while the picker was open: this readback proved
      // the previous bytes, not the ones the screen now holds.
      emit(
        state.copyWith(
          labelsVerifying: false,
          labelsFailure: const LegacyRescueLabelsOutdatedFailure(),
        ),
      );
      return;
    }
    switch (result) {
      case Ok():
        emit(
          state.copyWith(
            labelsVerifying: false,
            labelsVerifiedRevision: revision,
            labelsFailure: null,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            labelsVerifying: false,
            labelsVerifiedRevision: null,
            labelsFailure: failure,
          ),
        );
    }
  }

  /// Ends the authorized session: nothing stays open, the attestation is
  /// cleared and the adapter's grant is revoked.
  ///
  /// A first admission that is still running ends here too. Nothing secret
  /// exists yet, but the suspended classification still ends at a preparation
  /// that reads the historical PIN state and initializes its persistent attempt
  /// budget; revoking the adapter's generation cancels that admission before it
  /// prepares anything. The next one belongs to [resume], once.
  Future<void> lock() async {
    if (isClosed) return;
    _sessionEpoch++;
    // The snapshot belongs to the ended session and is captured again after
    // reauthorization; a save/verify proof is session-independent, so its
    // in-flight result is allowed to land and stays readable below.
    _labelsCall++;
    _inspectionCall++;
    _readWalletIds.clear();
    if (state.stage == LegacyRescueStage.admitting) {
      _admissionInvalidated = true;
      // A resume observed before this lock belonged to the foreground this
      // lock just ended. Keeping it would let the suspended attempt's answer
      // consume it and start an admission, and its preparation, while the app
      // is still away: only a resume after the last lock may admit.
      _resumePending = false;
      emit(state.copyWith(sessionEpoch: _sessionEpoch));
      if (await _release.execute() case Err()) {
        // The local session is over either way; there is nothing to show.
      }
      return;
    }
    if (state.stage == LegacyRescueStage.pinGate ||
        state.stage == LegacyRescueStage.backup) {
      // A store without a PIN resumes the same session on return: its labels
      // snapshot is captured again there, before any proof can count.
      emit(state.locked(_sessionEpoch, recaptureLabels: !state.pinRequired));
    } else {
      emit(state.copyWith(sessionEpoch: _sessionEpoch));
    }
    if (await _release.execute() case Err()) {
      // The local session is over either way; there is nothing to show.
    }
  }

  /// The app is back in the foreground.
  ///
  /// A first admission that never ran — the screen was mounted while the app
  /// was already away — starts here, and one a lock ended is attempted again,
  /// exactly once. A current attempt already running in the foreground is
  /// never duplicated, and a session that survived its lock keeps its own
  /// resume path: [recaptureLabels] for a store without a PIN, and nothing at
  /// all for an authorized one, which must not be admitted a second time.
  Future<void> resume() async {
    if (isClosed || state.stage != LegacyRescueStage.admitting) return;
    if (_admitting && !_admissionInvalidated) {
      // An attempt is already running in the foreground: nothing to redo.
      return;
    }
    // A fresh attempt consumes this request directly; one already in flight
    // ended by the last lock consumes it when its stale answer lands.
    _resumePending = _admissionInvalidated;
    await start();
  }

  /// Captures the labels source again for a session that survived a lock.
  ///
  /// Only a store without a PIN reaches this path: its backup view is the same
  /// session on return. The capture is required because the snapshot the lock
  /// preserved belongs to the view that was hidden, and an old zero count or an
  /// old verified revision must not unlock the next steps between the resume and
  /// this answer.
  Future<void> recaptureLabels() async {
    if (isClosed ||
        state.stage != LegacyRescueStage.backup ||
        state.pinRequired) {
      return;
    }
    await _loadLabels();
  }

  /// Revokes the adapter without emitting. Used while the screen is disposed.
  Future<void> revoke() async {
    if (isClosed) return;
    if (await _release.execute() case Err()) {
      // Best effort: the screen is going away.
    }
  }

  LegacyRescueState _readyState(LegacyRescueReady admission) {
    final lockoutSeconds = (admission.pinLockout.inMilliseconds / 1000).ceil();
    return state.copyWith(
      stage: admission.pinRequired
          ? LegacyRescueStage.pinGate
          : LegacyRescueStage.backup,
      terminal: null,
      pinRequired: admission.pinRequired,
      pinFailure: admission.pinRequired && admission.pinLockout > Duration.zero
          ? LegacyRescuePinLockedFailure(lockoutSeconds)
          : null,
      pinChecking: false,
      wallets: [
        for (var index = 0; index < admission.wallets.length; index++)
          LegacyRescueWalletState(
            wallet: admission.wallets[index].ref,
            number: index + 1,
            status: admission.wallets[index].isReadable
                ? LegacyRescueWalletStatus.sealed
                : LegacyRescueWalletStatus.unreadable,
            recovery: admission.wallets[index].recovery,
          ),
      ],
      attested: false,
      storageRechecked: false,
    );
  }

  /// Applies the readability of an unchanged inventory.
  ///
  /// An entry that can no longer be read closes its card and the attestation;
  /// one that can be read again becomes closed, never opened, because its
  /// viewer has not rendered in this session since.
  LegacyRescueState _withEntryReadability(LegacyRescueReady admission) {
    var next = state;
    for (final entry in admission.wallets) {
      final wallet = next.walletById(entry.ref.id);
      if (wallet == null) continue;
      if (!entry.isReadable && !wallet.isUnreadable) {
        next = next.withWalletStatus(
          entry.ref.id,
          LegacyRescueWalletStatus.unreadable,
        );
      } else if (entry.isReadable && wallet.isUnreadable) {
        next = next.withWalletStatus(
          entry.ref.id,
          LegacyRescueWalletStatus.sealed,
        );
      }
      final recovery = entry.recovery;
      if (recovery != null &&
          next.walletById(entry.ref.id)?.recovery != recovery) {
        next = next.withWalletRecovery(entry.ref.id, recovery);
      }
    }
    return next.copyWith(storageRechecked: true);
  }

  bool _sameInventory(LegacyRescueReady admission) {
    if (state.pinRequired != admission.pinRequired) return false;
    if (state.wallets.length != admission.wallets.length) return false;
    for (var index = 0; index < state.wallets.length; index++) {
      if (state.wallets[index].id != admission.wallets[index].ref.id) {
        return false;
      }
    }
    return true;
  }

  /// Ends the session in the terminal state.
  ///
  /// A terminal screen is the only destination, so the authorization that
  /// preceded it must not outlive it: the native grant is revoked here, after
  /// the epoch has already invalidated every in-flight operation. This is the
  /// single terminal transition, shared by the first admission, a re-inspection
  /// and a store-level read failure.
  Future<void> _enterTerminal(
    LegacyRescueTerminal kind, {
    required bool rechecked,
  }) async {
    _readWalletIds.clear();
    _labelsCall++;
    _inspectionCall++;
    _labelsProofCall++;
    emit(
      state.copyWith(
        stage: LegacyRescueStage.terminal,
        terminal: kind,
        pinChecking: false,
        pinFailure: null,
        wallets: const [],
        labelCount: null,
        labelsRevision: null,
        labelsSavedRevision: null,
        labelsVerifiedRevision: null,
        labelsLoading: false,
        labelsSaving: false,
        labelsVerifying: false,
        labelsFailure: null,
        attested: false,
        storageRechecked: rechecked,
        sessionEpoch: ++_sessionEpoch,
      ),
    );
    if (await _release.execute() case Err()) {
      // Best effort: the terminal state already keeps the app away.
    }
  }

  /// The terminal stage a store-level read failure belongs to, or `null` when
  /// the failure is bounded to one wallet.
  LegacyRescueTerminal? _storeFailureTerminal(LegacyRescueFailure failure) {
    return switch (failure) {
      LegacyRescueStoreUnreadableFailure() => LegacyRescueTerminal.unreadable,
      LegacyRescueStoreAmbiguousFailure() => LegacyRescueTerminal.ambiguous,
      _ => null,
    };
  }

  LegacyRescueTerminal _terminalFor(LegacyRescueFailure failure) {
    return failure is LegacyRescueStoreAmbiguousFailure
        ? LegacyRescueTerminal.ambiguous
        : LegacyRescueTerminal.unreadable;
  }

  Future<void> _loadLabels() async {
    final epoch = _sessionEpoch;
    final call = ++_labelsCall;
    // A pending capture leaves the current reason on screen only until this
    // call answers: the panel shows the loader while [labelsLoading] is true.
    // It is not cleared here, because a save or verify failure describes the
    // user's own file action on the same bytes, and the answer below decides
    // whether it still applies.
    emit(state.copyWith(labelsLoading: true));
    final result = await _readLabelsSnapshot.execute();
    if (isClosed || epoch != _sessionEpoch || call != _labelsCall) return;
    switch (result) {
      case Ok(:final value):
        final changed =
            state.labelsRevision != null &&
            state.labelsRevision != value.revision;
        emit(
          state.copyWith(
            labelCount: value.count,
            labelsRevision: value.revision,
            // A proof for the previous opaque revision cannot survive a capture
            // of different bytes, even when the count is unchanged.
            labelsSavedRevision: changed ? null : state.labelsSavedRevision,
            labelsVerifiedRevision: changed
                ? null
                : state.labelsVerifiedRevision,
            labelsLoading: false,
            labelsFailure: _labelsFailureAfterCapture(
              revision: value.revision,
              count: value.count,
            ),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            labelCount: null,
            labelsRevision: null,
            labelsSavedRevision: null,
            labelsVerifiedRevision: null,
            labelsLoading: false,
            labelsFailure: failure,
          ),
        );
    }
  }

  /// Re-reads the labels count after a physical re-inspection. An unchanged
  /// opaque revision preserves a verified file; a changed one makes the earlier
  /// readback outdated without touching the seed attestation.
  Future<void> _recheckLabels() async {
    final epoch = _sessionEpoch;
    final call = ++_labelsCall;
    emit(state.copyWith(labelsLoading: true));
    final result = await _readLabelsSnapshot.execute();
    if (isClosed || epoch != _sessionEpoch || call != _labelsCall) return;
    switch (result) {
      case Ok(:final value):
        final changed =
            state.labelsRevision != null &&
            state.labelsRevision != value.revision;
        emit(
          state.copyWith(
            labelCount: value.count,
            labelsRevision: value.revision,
            // A different count or a different opaque revision means the
            // validated bytes changed, even when the count did not. A save or
            // a readback for the old revision is no proof for this one.
            labelsSavedRevision: changed ? null : state.labelsSavedRevision,
            labelsVerifiedRevision: changed
                ? null
                : state.labelsVerifiedRevision,
            labelsLoading: false,
            labelsFailure: _labelsFailureAfterCapture(
              revision: value.revision,
              count: value.count,
            ),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            labelCount: null,
            labelsRevision: null,
            labelsSavedRevision: null,
            labelsVerifiedRevision: null,
            labelsLoading: false,
            labelsFailure: failure,
          ),
        );
    }
  }

  /// The labels failure that survives a capture answering [revision].
  ///
  /// A save or readback failure describes the user's own file action on the
  /// bytes that were current when it happened: re-reading the same opaque
  /// revision preserves it. Reading different bytes makes that reason
  /// inapplicable, so it is dropped even when the failed action had already
  /// cleared its own proof; an earlier proof for those bytes becomes outdated
  /// instead. A store with nothing to export has no file action to describe.
  LegacyRescueFailure? _labelsFailureAfterCapture({
    required int revision,
    required int count,
  }) {
    final previousRevision = state.labelsRevision;
    if (previousRevision == null) {
      // No earlier capture answered: a failed first capture is replaced.
      return null;
    }
    if (previousRevision == revision) return state.labelsFailure;
    final hadProof =
        state.labelsSavedRevision != null ||
        state.labelsVerifiedRevision != null;
    return hadProof && count > 0
        ? const LegacyRescueLabelsOutdatedFailure()
        : null;
  }
}
