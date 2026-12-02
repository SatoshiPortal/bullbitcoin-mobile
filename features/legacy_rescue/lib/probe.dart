/// The background-safe probe of a previous install's storage.
///
/// A headless engine imports this library alone: it needs to know whether it
/// must leave storage to the foreground, not to mount the rescue screen. The
/// foreground composition uses `package:legacy_rescue/legacy_rescue.dart`.
library;

export 'src/public/legacy_rescue.dart' show LegacyRescueProbe;
