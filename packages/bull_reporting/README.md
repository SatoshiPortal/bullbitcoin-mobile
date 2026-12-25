# Bull reporting

Error reporting starts in release builds only after foreground storage preparation and wizard apply, and only on an affirmative read from the authoritative Preferences database. A pending wizard refusal vetoes activation even if the database still says yes. SharedPreferences only supplies a display hint to the wizard. Migration diagnostics remain available in local support logs; the Sentry Flutter plugin does not start during migration. Dart filters reject structured logs and metrics emitted by the Dart SDK.

Withdrawing consent immediately disables the Dart capture gate and attempts to close the SDK if it was started. If closing the SDK throws, native reporting shutdown cannot be confirmed. Enabling reporting in Settings takes effect on the next launch unless an unresolved wizard refusal vetoes it.
