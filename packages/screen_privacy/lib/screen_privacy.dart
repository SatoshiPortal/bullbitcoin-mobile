/// Screen-capture protection for sensitive screens (recovery phrase, seed
/// views): blocks screenshots and screen recording via the OS secure flag
/// (Android `FLAG_SECURE`, iOS secure overlay).
///
/// A screen opts in with the [PrivacyScreen] mixin; the process-wide
/// [ScreenCaptureProtection] controller reference-counts protected screens and
/// gates the flag on the user's preference.
///
/// A screen decides twice, from two sources, and both are needed:
///
/// * `enableScreenPrivacy()` answers once, when it settles, and a screen draws
///   its secret only after it returned `true`. That answer cannot be retracted.
/// * The OS flag is app-wide and every platform call sets it absolutely, so a
///   call issued for an older state can land later and clear it. The pass that
///   issued it repairs the flag, but a repair is another platform call the
///   platform can refuse. `screenPrivacyChanges` therefore publishes the
///   permission as each pass settles: `false` means a mounted screen must hide
///   the secret it is showing, and only a later confirmed `true` brings it back.
///   `screenPrivacyPermitted` is the same value for an action taken at that
///   moment, such as copying a key, and for a gate that starts after the
///   stream's last event: a `BullScreenPrivacyGate` takes it as
///   `protectionGranted` beside the stream, because a broadcast stream cannot
///   replay a revocation that settled before the gate listened.
///
/// Between the stale call landing and the repair settling, the flag can be off
/// while a screen still shows its secret: that window is one platform round
/// trip, and nothing in Dart can observe the flag itself. Turning the
/// preference off still lets the secret show, as the user asked.
library;

export 'src/privacy_screen.dart';
export 'src/screen_capture_protection.dart';
