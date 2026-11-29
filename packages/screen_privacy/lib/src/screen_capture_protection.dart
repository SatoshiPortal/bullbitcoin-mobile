import 'dart:async';

import 'package:logging/logging.dart';
import 'package:no_screenshot/no_screenshot.dart';

final _log = Logger('ScreenCaptureProtection');

/// Controls OS-level screen-capture blocking (Android `FLAG_SECURE`, iOS secure
/// overlay) via the `no_screenshot` plugin.
///
/// The flag is app-wide, not per-screen, so it must be reference counted: this
/// counts how many protected screens are mounted and only clears the flag once
/// the last one is gone. It also honours the user preference ([enabledByUser]).
/// A process-wide singleton, because the flag it manages is process-wide.
///
/// The flag each platform call sets is absolute, not a counter, so a call
/// issued for one state can land after a call issued for another and leave the
/// flag at the older one: a screen handing its protection back while the next
/// one takes it could leave capture blocked off on a screen that was just told
/// it may show its words. Every pass therefore re-reads the state it wants once
/// its call returns, and applies it again if a request changed it meanwhile.
class ScreenCaptureProtection {
  ScreenCaptureProtection._();

  static final ScreenCaptureProtection instance = ScreenCaptureProtection._();

  final NoScreenshot _noScreenshot = NoScreenshot.instance;

  int _activeCount = 0;
  bool _enabledByUser = true;

  /// Whether the user wants sensitive screens protected from capture.
  ///
  /// Defaults to `true` so protection is on before settings have loaded and if
  /// the setting is ever unavailable — a fail-safe default for key material.
  bool get enabledByUser => _enabledByUser;

  set enabledByUser(bool value) {
    if (_enabledByUser == value) return;
    _enabledByUser = value;
    _request();
  }

  /// Registers one more mounted protected screen.
  ///
  /// Returns whether the screen may show its secret: capture blocking is in
  /// effect, or the user turned it off. `false` means the plugin refused or
  /// failed, and the secret must stay hidden.
  ///
  /// The answer covers the state after this pass has settled, never the state
  /// it started from.
  Future<bool> acquire() {
    _activeCount++;
    return _reconcile();
  }

  /// Applies the current state again — the retry for an [acquire] that
  /// returned `false`. Same verdict as [acquire].
  Future<bool> resync() => _reconcile();

  /// Unregisters one previously [acquire]d protected screen.
  Future<void> release() async {
    if (_activeCount > 0) _activeCount--;
    await _reconcile();
  }

  /// Whether capture must be blocked for the state the app is in now.
  bool get _shouldProtect => _enabledByUser && _activeCount > 0;

  /// Applies the state that is wanted now, as often as another request keeps
  /// changing it, and reports the verdict of the call that settled it.
  ///
  /// The loop is what keeps a stale call from outliving its request: a call
  /// that resolves after the state has moved on is followed by another one for
  /// the new state, so the flag can never be left at the value of a request
  /// that has been superseded. It terminates because each further round needs
  /// a request to have changed the state, and requests are finite.
  Future<bool> _reconcile() async {
    while (true) {
      final wanted = _shouldProtect;
      final verdict = await _apply(wanted);
      if (wanted == _shouldProtect) return verdict;
    }
  }

  /// Starts a pass whose answer nobody waits for, as the preference setter
  /// needs, and logs a failure it cannot otherwise report.
  ///
  /// The pass re-derives the state it applies when it runs and settles the
  /// latest applicable call, as every pass does: the state it settles on is
  /// the one wanted now, not the one in force when it was requested. Passes
  /// may overlap, so this one does not exclude a concurrent one; each
  /// re-checks the wanted state after its own call returns.
  void _request() {
    unawaited(
      _reconcile().then<void>(
        (_) {},
        onError: (Object error, StackTrace trace) {
          _log.severe('capture blocking was not applied', error, trace);
        },
      ),
    );
  }

  /// One platform call. It never throws: a screen that cannot be protected is
  /// reported as a refusal, which is the caller's signal to hide its secret.
  Future<bool> _apply(bool shouldProtect) async {
    try {
      if (shouldProtect) {
        // `false` is the plugin saying the flag is not set (no window yet on
        // iOS, a native failure on Android): not a secret screen's green light.
        final protected = await _noScreenshot.screenshotOff();
        if (!protected) {
          _log.severe('capture blocking was refused by the platform');
        }
        return protected;
      }
      await _noScreenshot.screenshotOn();
      return true;
    } catch (e, st) {
      // Callers fire-and-forget this, so a platform-channel failure would
      // otherwise vanish as an unhandled async error. On a secret screen a
      // silent failure means we may be showing the mnemonic without
      // FLAG_SECURE set, so make it loud rather than let it disappear.
      _log.severe(
        'failed to ${shouldProtect ? 'enable' : 'disable'} capture blocking',
        e,
        st,
      );
      return !shouldProtect;
    }
  }
}
