import 'package:meta/meta.dart';

/// What the native rescue found on disk.
///
/// [empty] holds no entry and [gcm] only entries of the current plugin. [esp]
/// and [cbc] are the layouts only previous builds wrote, and [mixed] is a store
/// holding one of them beside another layout: all three are rescued.
enum LegacyStoreFormat { empty, gcm, esp, cbc, mixed }

enum LegacyRevealStatus { authorized, rejected, locked }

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

  /// Opaque per-engine identity of this preparation, not a grant or a secret.
  final int preparation;

  const LegacyPreparation({
    required this.format,
    required this.pinRequired,
    required this.seedCount,
    required this.retryAfter,
    required this.preparation,
  });
}

/// The outcome of one reveal.
///
/// [seeds] and [unreadable] are present only when the historical PIN was
/// accepted or was not required: the stored wallet records by the name the
/// previous install filed them under, and the names of those the native read
/// found but could not open. Both together are the inventory the store holds,
/// which is what a count check must compare against.
final class LegacyRevealReply {
  final LegacyRevealStatus status;
  final Duration retryAfter;
  final Map<String, String> seeds;
  final List<String> unreadable;

  /// A whole layout of the store could not be opened, so the inventory may be
  /// missing wallets that are not even named.
  final bool incomplete;

  const LegacyRevealReply({
    required this.status,
    this.retryAfter = Duration.zero,
    this.seeds = const {},
    this.unreadable = const [],
    this.incomplete = false,
  });

  /// Every wallet record the read found, readable or not.
  int get length => seeds.length + unreadable.length;
}

/// The native channel, behind a typed seam.
///
/// The Dart side tests through this interface rather than through a
/// MethodChannel mock, so a test exercises the same parsing and mapping the
/// device build uses. Only fixed codes cross it; an implementation never
/// carries a stored value or a foreign message into an exception.
abstract interface class LegacyRescueTransport {
  Future<LegacyInspection> inspect();

  /// Records the current plugin as this device's owner when no install has
  /// left anything on it, and answers whether it did. It never writes a secure
  /// store.
  Future<bool> claim();

  Future<LegacyPreparation> prepare();

  /// Compares [pin] with the historical one and returns the seeds when it is
  /// accepted. A store with no historical PIN answers to an empty [pin].
  Future<LegacyRevealReply> reveal(String pin, int preparation);

  /// Revokes only the session identified by [preparation]. A stale handle is
  /// denied and cannot revoke another session on the same engine.
  Future<void> lock(int preparation);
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
