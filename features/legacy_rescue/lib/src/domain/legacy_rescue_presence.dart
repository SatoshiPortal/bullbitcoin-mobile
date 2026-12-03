import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';

/// What the previous install's storage looks like, without opening anything.
///
/// [normal] is a fresh install or a store in the current format: the ordinary
/// flow owns it. [legacyCandidate] is a store filed under one of the historical
/// ciphers, which only the foreground rescue may read. [blocked] is surviving
/// data of a previous install without any store: neither a restore offer nor
/// a delete.
enum LegacyRescuePresence { normal, legacyCandidate, blocked }

/// The inspection-only classification both the startup admission and the
/// background probe take, before any PIN or seed is touched.
///
/// The seam the package's own tests use; the background passes
/// [LegacyRescueProbe.inspect] and the foreground [admitLegacyStore].
typedef LegacyRescueInspect =
    Future<Result<LegacyRescuePresence, LegacyRescueFailure>> Function();
