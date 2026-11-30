import 'package:screen_privacy/src/screen_capture_protection.dart';

/// Adds screen-capture protection to a screen for as long as it is mounted.
///
/// Call [enableScreenPrivacy] when the screen appears (in `initState` or a
/// stored future) and [disableScreenPrivacy] once when it goes away (in
/// `dispose`). A screen that shows a secret draws it only once
/// [enableScreenPrivacy] has returned `true`, and keeps watching
/// [screenPrivacyPermitted]: that answer can be taken back afterwards, so the
/// secret is hidden again through [screenPrivacyChanges] until a later pass is
/// confirmed.
mixin PrivacyScreen {
  bool _privacyAcquired = false;

  /// Whether this screen may show its secret right now.
  ///
  /// The live view of the confirmation [enableScreenPrivacy] waited for: it
  /// turns `false` when a later platform call takes the protection back, so a
  /// screen that reveals on tap or on a command reads it at that moment instead
  /// of trusting the answer it got when it mounted.
  ///
  /// A screen that hands a secret to `BullScreenPrivacyGate` also passes this
  /// value as the gate's `protectionGranted`: the gate builds after its screen's
  /// future may have settled, so it needs the permission as it stands rather
  /// than only [screenPrivacyChanges], which cannot replay what it missed.
  bool get screenPrivacyPermitted =>
      ScreenCaptureProtection.instance.permitsSecret;

  /// [screenPrivacyPermitted] as it changes.
  ///
  /// Pass it to `BullScreenPrivacyGate` as `protectionChanges` so a secret that
  /// is already on screen is hidden when the protection is revoked.
  Stream<bool> get screenPrivacyChanges =>
      ScreenCaptureProtection.instance.permissionChanges;

  /// Whether the secret may be shown. Calling it again after `false` retries
  /// without counting the screen twice.
  Future<bool> enableScreenPrivacy() async {
    if (_privacyAcquired) return ScreenCaptureProtection.instance.resync();
    _privacyAcquired = true;
    return ScreenCaptureProtection.instance.acquire();
  }

  Future<void> disableScreenPrivacy() async {
    if (!_privacyAcquired) return;
    _privacyAcquired = false;
    await ScreenCaptureProtection.instance.release();
  }
}
