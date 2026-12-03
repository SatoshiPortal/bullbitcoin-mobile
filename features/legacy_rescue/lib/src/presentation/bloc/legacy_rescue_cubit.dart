import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_state.dart';
import 'package:legacy_rescue/src/domain/usecases/open_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/domain/usecases/release_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/domain/usecases/reveal_legacy_rescue_usecase.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Thin orchestrator of the terminal legacy rescue.
///
/// It owns the session boundary only: the epoch that makes a stale answer
/// unable to paint anything, the automatic reveal of a store that has no PIN,
/// and the cleanup that ends the session when the app leaves the foreground.
final class LegacyRescueCubit extends Cubit<LegacyRescueState> {
  final OpenLegacyRescueUsecase _open;
  final RevealLegacyRescueUsecase _reveal;
  final ReleaseLegacyRescueUsecase _release;

  int _sessionEpoch = 0;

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
    required this._open,
    required this._reveal,
    required this._release,
  }) : super(const LegacyRescueState.admitting());

  /// Classifies the previous install's storage and shows its PIN gate, or
  /// reveals a store that has no PIN.
  ///
  /// A store the shell did not route away but that answers as blocked is
  /// terminal here: the two safety sentences and support, never a restore or an
  /// uninstall instruction. A read that failed is not that: it shows the same
  /// sentences with a retry, because the store behind it may be intact.
  ///
  /// An admission only runs in the foreground. A lock that lands while this
  /// attempt is suspended in the native classification ends it; [resume]
  /// attempts it again, exactly once.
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
        final result = await _open.execute();
        if (isClosed) return;
        if (epoch != _sessionEpoch) {
          // A lock ended this attempt while its classification was suspended.
          // Its answer is not this session's; the loop only attempts again once
          // a resume was actually observed.
          continue;
        }
        switch (result) {
          case Err():
            await _enterUnavailable();
          case Ok(:final value):
            switch (value) {
              case LegacyRescueReady(:final pinRequired, :final pinLockout):
                if (pinRequired) {
                  emit(
                    state.copyWith(
                      stage: LegacyRescueStage.pinGate,
                      pinRequired: true,
                      pinFailure: pinLockout > Duration.zero
                          ? LegacyRescuePinLockedFailure(_seconds(pinLockout))
                          : null,
                      pinChecking: false,
                    ),
                  );
                } else {
                  // A store with no PIN needs no comparison: its phrases are
                  // revealed at once, and the loading state stays until they
                  // are on screen.
                  emit(
                    state.copyWith(
                      pinRequired: false,
                      pinChecking: false,
                      pinFailure: null,
                    ),
                  );
                  await _revealWith('', epoch);
                }
              case LegacyRescueBlocked():
                await _enterTerminal();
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
    await _revealWith(pin, epoch);
  }

  /// Ends the session: nothing stays painted and the native rescue is closed.
  ///
  /// A backgrounded screen must not keep a readable session alive, so a
  /// PIN-protected store asks for the PIN again on return and a store without
  /// one is revealed again. A first admission still running ends here too.
  Future<void> lock() async {
    if (isClosed) return;
    if (state.stage == LegacyRescueStage.terminal ||
        state.stage == LegacyRescueStage.unavailable) {
      return;
    }
    _sessionEpoch++;
    if (state.stage == LegacyRescueStage.admitting) {
      _admissionInvalidated = true;
      // A resume observed before this lock belonged to the foreground this lock
      // just ended: only a resume after the last lock may admit.
      _resumePending = false;
      emit(state.copyWith(sessionEpoch: _sessionEpoch));
      if (await _release.execute() case Err()) {
        // The local session is over either way; there is nothing to show.
      }
      return;
    }
    emit(state.locked(_sessionEpoch));
    if (await _release.execute() case Err()) {
      // The local session is over either way; there is nothing to show.
    }
  }

  /// The app is back in the foreground.
  ///
  /// An admission that never ran starts here, and one a lock ended is attempted
  /// again, exactly once. A current attempt already running in the foreground
  /// is never duplicated.
  Future<void> resume() async {
    if (isClosed || state.stage != LegacyRescueStage.admitting) return;
    if (_admitting && !_admissionInvalidated) return;
    _resumePending = _admissionInvalidated;
    await start();
  }

  /// Reads the store again after a failed attempt, at the user's request.
  Future<void> retry() async {
    if (isClosed || state.stage != LegacyRescueStage.unavailable) return;
    _admissionInvalidated = false;
    _resumePending = false;
    emit(state.locked(++_sessionEpoch));
    await start();
  }

  /// Closes the native rescue without emitting. Used while the screen is
  /// disposed.
  Future<void> revoke() async {
    if (isClosed) return;
    if (await _release.execute() case Err()) {
      // Best effort: the screen is going away.
    }
  }

  /// Reveals the phrases for [pin] in the session [epoch].
  ///
  /// A PIN failure stays on the gate with its localized reason, including the
  /// reader's remaining cooldown. Anything else is a read that failed, which the
  /// user may retry.
  Future<void> _revealWith(String pin, int epoch) async {
    final result = await _reveal.execute(pin);
    if (isClosed || epoch != _sessionEpoch) return;
    switch (result) {
      case Ok(:final value):
        if (value.isEmpty) {
          await _enterUnavailable();
          return;
        }
        emit(
          state.copyWith(
            stage: LegacyRescueStage.backup,
            pinChecking: false,
            pinFailure: null,
            backup: value,
          ),
        );
      case Err(:final failure):
        if (_belongsToPinGate(failure)) {
          emit(
            state.copyWith(
              stage: LegacyRescueStage.pinGate,
              pinChecking: false,
              pinFailure: failure,
            ),
          );
          return;
        }
        await _enterUnavailable();
    }
  }

  bool _belongsToPinGate(LegacyRescueFailure failure) {
    if (!state.pinRequired) return false;
    return failure is LegacyRescuePinRejectedFailure ||
        failure is LegacyRescuePinLockedFailure ||
        failure is LegacyRescuePinUnavailableFailure;
  }

  /// Ends the session on the retryable state.
  ///
  /// The retry is offered only once the failed session is closed, so a retry
  /// never lands while the attempt that failed is still running.
  Future<void> _enterUnavailable() async {
    _sessionEpoch++;
    final _ = await _release.execute();
    if (isClosed) return;
    emit(
      LegacyRescueState(
        stage: LegacyRescueStage.unavailable,
        sessionEpoch: ++_sessionEpoch,
      ),
    );
  }

  /// Ends the session in the terminal state. A terminal screen is the only
  /// destination, so the session that preceded it must not outlive it.
  Future<void> _enterTerminal() async {
    emit(
      LegacyRescueState(
        stage: LegacyRescueStage.terminal,
        sessionEpoch: ++_sessionEpoch,
      ),
    );
    if (await _release.execute() case Err()) {
      // Best effort: the terminal state already keeps the app away.
    }
  }

  static int _seconds(Duration duration) =>
      duration <= Duration.zero ? 0 : (duration.inMilliseconds / 1000).ceil();
}
