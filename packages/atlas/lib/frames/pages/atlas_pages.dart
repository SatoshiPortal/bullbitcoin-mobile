import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/pages/backup_options_frame.dart';
import 'package:atlas/frames/pages/onboarding_splash_frame.dart';
import 'package:atlas/frames/pages/pin_unlock_frame.dart';
import 'package:atlas/frames/pages/send_payment_frame.dart';
import 'package:atlas/frames/pages/settings_hub_frame.dart';

/// The frames that come from `bull_pages`, keyed by manifest id.
///
/// A page in `bull_pages` is presentational and web-compilable, so both tiers
/// attach the same builder: it renders on the desktop and in the browser, and
/// attaching it once is what keeps the two builds showing the same screen.
///
/// A page frame mounts its page with `AtlasNavigableFrame`, which supplies the
/// theme, the bull_ui localizations and a nested router at the entry's own
/// path — the three things the app provides and a bare widget does not. Only a
/// route entry (one with a `path`) can be framed here.
final Map<String, AtlasFrameBuilder> atlasPageFrames = {
  'start-app-unlock': (entry) => PinUnlockFrame(entry: entry),
  'start-splash': (entry) => OnboardingSplashFrame(entry: entry),
  'settings-hub': (entry) => SettingsHubFrame(entry: entry),
  'backup-options': (entry) => BackupOptionsFrame(entry: entry),
  'send-payment': (entry) => SendPaymentFrame(entry: entry),
};
