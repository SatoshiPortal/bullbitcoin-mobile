/// The terminal, read-only rescue of a previous install's FSS9 recovery
/// phrases.
///
/// Composition uses [LegacyRescueFeature] to admit the rescue before ordinary
/// startup. A headless engine asks [LegacyRescueProbe.backgroundMustDefer]
/// whether it must leave storage to the foreground. Everything else, including
/// the native transport, sessions, failures and sealed phrase widgets, stays
/// inside this member.
library;

export 'src/legacy_rescue_feature.dart' show LegacyRescueFeature;
export 'src/public/legacy_rescue.dart' show LegacyRescueProbe;
