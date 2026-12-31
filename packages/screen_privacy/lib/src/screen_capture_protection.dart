import 'dart:async';

import 'package:bull_logger/bull_logger.dart';
import 'package:no_screenshot/no_screenshot.dart';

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
///
/// That repair is itself a platform call, and the platform can refuse it. The
/// verdict of a repair cannot be delivered through the `Future<bool>` of an
/// [acquire] that already returned `true`, so the permission is also published
/// ([permitsSecret], [permissionChanges]) as each pass settles. A screen that
/// was allowed to show its secret hides it again when a later outcome takes
/// that permission back, and only a later confirmed pass gives it back.
class ScreenCaptureProtection {
  ScreenCaptureProtection._();

  static final ScreenCaptureProtection instance = ScreenCaptureProtection._();

  final NoScreenshot _noScreenshot = NoScreenshot.instance;

  final StreamController<bool> _permissionChanges =
      StreamController<bool>.broadcast();

  bool _permitsSecret = false;
  int _activeCount = 0;
  bool _enabledByUser = true;

  /// Whether a mounted protected screen may show its secret now.
  ///
  /// `true` means capture blocking is in effect for it, or the user turned
  /// protection off. `false` is the only safe answer while nothing has been
  /// confirmed: the platform refused, failed, or the flag may have been left
  /// off by a call issued for an older state. Starts `false`, because nothing
  /// has been confirmed yet.
  ///
  /// This is the live view of [acquire]'s answer: it changes after the call it
  /// describes has settled, so an acquisition that succeeded can be revoked.
  bool get permitsSecret => _permitsSecret;

  /// [permitsSecret] as it changes, for screens that already show a secret.
  ///
  /// Emits after every pass that settles on a new verdict. A listener that
  /// needs the initial value reads [permitsSecret]; `false` means the secret it
  /// is showing must be hidden at once.
  Stream<bool> get permissionChanges => _permissionChanges.stream;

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

  /// Applies the preference even if unchanged and returns whether the platform
  /// confirmed the settled state. This is distinct from [permitsSecret].
  Future<bool> setEnabledByUser(bool value) async {
    _enabledByUser = value;
    return (await _reconcile()).confirmed;
  }

  /// Registers one more mounted protected screen.
  ///
  /// Returns whether the screen may show its secret: capture blocking is in
  /// effect, or the user turned it off. `false` means the plugin refused or
  /// failed, and the secret must stay hidden.
  ///
  /// The answer covers the state after this pass has settled, never the state
  /// it started from. It is not final either: a later pass can revoke it, which
  /// is what [permitsSecret] and [permissionChanges] report.
  Future<bool> acquire() async {
    _activeCount++;
    return (await _reconcile()).permits;
  }

  /// Applies the current state again — the retry for an [acquire] that
  /// returned `false`. Same verdict as [acquire], and the only way to give a
  /// revoked permission back.
  Future<bool> resync() async => (await _reconcile()).permits;

  /// Unregisters one previously [acquire]d protected screen.
  ///
  /// Its verdict is not delivered to anyone: when the pass that releases one
  /// screen repairs the flag for the others, a refusal is published through
  /// [permissionChanges] instead.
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
  ///
  /// The verdict is also published, because it is the last word on a screen
  /// that was already told it may show its secret: a refused repair revokes
  /// that permission instead of leaving it to a future that cannot be retracted.
  Future<({bool permits, bool confirmed})> _reconcile() async {
    while (true) {
      final wanted = _shouldProtect;
      final verdict = await _apply(wanted);
      if (wanted == _shouldProtect) {
        _publishPermission(verdict.permits);
        return verdict;
      }
    }
  }

  /// Records the permission a settled pass leaves behind and tells the screens
  /// that show secrets about a change.
  ///
  /// Only a settled pass publishes: while a call is in flight nothing has been
  /// confirmed, and the pass that issued it will report the outcome that
  /// counts.
  void _publishPermission(bool permitsSecret) {
    if (_permitsSecret == permitsSecret) return;
    _permitsSecret = permitsSecret;
    _permissionChanges.add(permitsSecret);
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
          log.severe(
            message: 'screen_privacy: capture blocking was not applied',
            error: error is String ? 'thrown String' : error,
            trace: trace,
          );
        },
      ),
    );
  }

  /// One platform call. Failure to block revokes permission to show a secret;
  /// failure to unblock leaves permission intact because capture may still be
  /// blocked, but the requested OS state was not confirmed.
  Future<({bool permits, bool confirmed})> _apply(bool shouldProtect) async {
    try {
      if (shouldProtect) {
        // `false` is the plugin saying the flag is not set (no window yet on
        // iOS, a native failure on Android): not a secret screen's green light.
        final protected = await _noScreenshot.screenshotOff();
        if (!protected) {
          log.warning(
            'screen_privacy: capture blocking was refused by the platform',
          );
        }
        return (permits: protected, confirmed: protected);
      }
      final allowed = await _noScreenshot.screenshotOn();
      if (!allowed) {
        log.warning(
          'screen_privacy: capture unblocking was refused by the platform',
        );
      }
      return (permits: true, confirmed: allowed);
    } catch (e, st) {
      // Callers fire-and-forget this, so a platform-channel failure would
      // otherwise vanish as an unhandled async error. On a secret screen a
      // silent failure means we may be showing the mnemonic without
      // FLAG_SECURE set, so make it loud rather than let it disappear.
      log.severe(
        message:
            'screen_privacy: failed to '
            '${shouldProtect ? 'enable' : 'disable'} capture blocking',
        error: e,
        trace: st,
      );
      return (permits: !shouldProtect, confirmed: false);
    }
  }
}
