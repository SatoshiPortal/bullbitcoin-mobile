import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';

/// What the previous install's storage looks like, without opening anything.
///
/// [normal] is a fresh install or a store in the current format: the ordinary
/// flow owns it. [legacyCandidate] is a store filed under one of the historical
/// ciphers, which only the foreground rescue may read. [blocked] is surviving
/// data without a readable store, or cipher layouts this build cannot own:
/// neither a restore offer nor a delete.
enum LegacyRescuePresence { normal, legacyCandidate, blocked }

/// The inspection-only classification both the startup admission and the
/// background probe take, before any PIN or seed is touched.
///
/// The seam the package's own tests use; production passes
/// [LegacyRescueProbe.inspect].
typedef LegacyRescueInspect =
    Future<Result<LegacyRescuePresence, LegacyRescueFailure>> Function();
