import 'package:meta/meta.dart';

/// What the native rescue found on disk.
///
/// [empty] is the only value that means "no store": the current cipher, the
/// two historical ones, and the two ambiguous classifications are all evidence
/// of something that must not be read as a fresh install.
enum LegacyStoreFormat { empty, gcm, esp, cbc, mixed, unknown }

enum LegacyAuthorizationStatus { authorized, rejected, locked }

/// The result of a read-only inspection.
final class LegacyInspection {
  final LegacyStoreFormat format;
  final bool sourcePresent;

  /// Files of a previous install exist even if no secure storage does.
  final bool priorStoreHint;

  const LegacyInspection({
    required this.format,
    required this.sourcePresent,
    required this.priorStoreHint,
  });
}

/// What the rescue needs before asking for a PIN. No stored value, no PIN.
final class LegacyPreparation {
  final LegacyStoreFormat format;
  final bool pinRequired;
  final int seedCount;
  final Duration retryAfter;

  const LegacyPreparation({
    required this.format,
    required this.pinRequired,
    required this.seedCount,
    required this.retryAfter,
  });
}

/// The outcome of a PIN comparison. A grant exists only when authorized.
final class LegacyAuthorization {
  final LegacyAuthorizationStatus status;
  final String? grant;
  final Duration retryAfter;

  const LegacyAuthorization({
    required this.status,
    required this.retryAfter,
    this.grant,
  });
}

/// The native channel, behind a typed seam.
///
/// The Dart side tests through this interface rather than through a
/// MethodChannel mock, so a test exercises the same parsing and mapping the
/// device build uses. Only fixed codes cross it; an implementation never
/// carries a stored value or a foreign message into an exception.
abstract interface class LegacyRescueTransport {
  Future<LegacyInspection> inspect();

  Future<LegacyPreparation> prepare();

  Future<LegacyAuthorization> authorize(String pin);

  /// The whitelisted seed entries, keyed by `seed_<fingerprint>`.
  Future<Map<String, String>> readSeeds(String grant);

  /// Revokes the native grant. Idempotent.
  Future<void> lock();
}

/// A failure raised below the repository, as one of the native fixed codes.
///
/// Never wraps a foreign exception message: the code is the whole payload.
final class LegacyRescueException implements Exception {
  final String code;

  @internal
  const LegacyRescueException(this.code);

  @override
  String toString() => 'LegacyRescueException($code)';
}
