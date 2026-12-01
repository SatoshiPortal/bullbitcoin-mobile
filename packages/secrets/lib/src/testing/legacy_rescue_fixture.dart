import 'dart:async';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/src/data/data.dart';
import 'package:secrets/src/domain/domain.dart';
import 'package:secrets/src/public/legacy_rescue.dart';

/// A scripted stand-in for the native legacy channel.
///
/// It speaks the same typed transport the device build uses, so a test
/// exercises the real admission mapping, the real failure mapping and the real
/// seed parsing. Responses are plain fields: set them before the call that
/// reads them, and inspect [calls] to see what crossed the seam.
final class FakeLegacyRescueTransport implements LegacyRescueTransport {
  /// Returned by [inspect]; replace to script another classification.
  LegacyInspection inspection = const LegacyInspection(
    format: LegacyStoreFormat.cbc,
    sourcePresent: true,
    priorStoreHint: true,
  );

  /// Returned by [prepare].
  LegacyPreparation preparation = const LegacyPreparation(
    format: LegacyStoreFormat.cbc,
    pinRequired: true,
    seedCount: 1,
    retryAfter: Duration.zero,
  );

  /// Returned by [authorize]. Swapping it between calls scripts a wrong PIN
  /// followed by a right one.
  LegacyAuthorization authorization = const LegacyAuthorization(
    status: LegacyAuthorizationStatus.authorized,
    grant: 'grant-00000000000000000000000000000000',
    retryAfter: Duration.zero,
  );

  Map<String, String> _seeds = const {};

  /// Returned by [readSeeds], keyed by its stored `seed_<fingerprint>` name.
  ///
  /// Assigning keeps [preparation]'s count in step with the store, as a device
  /// does: a test that wants the store to have changed since preparation
  /// assigns [preparation] afterwards.
  Map<String, String> get seeds => _seeds;

  set seeds(Map<String, String> value) {
    _seeds = value;
    preparation = LegacyPreparation(
      format: preparation.format,
      pinRequired: preparation.pinRequired,
      seedCount: value.length,
      retryAfter: preparation.retryAfter,
    );
  }

  /// Seed names the native read could not open, reported by fingerprint.
  ///
  /// They count toward the prepared inventory, so a test that scripts one also
  /// sets [preparation] to the matching `seedCount`.
  List<String> unreadableSeeds = const [];

  /// Thrown by the next call to the named method, when set.
  LegacyRescueException? inspectFailure;
  LegacyRescueException? prepareFailure;
  LegacyRescueException? authorizeFailure;
  LegacyRescueException? readFailure;
  LegacyRescueException? lockFailure;

  /// Every method called, in order.
  final List<String> calls = [];

  /// Every PIN submitted, in order. Test input only.
  final List<String> pins = [];

  /// Every grant presented, in order.
  final List<String> grants = [];

  /// Awaited before [authorize] answers, so a test can hold one call open and
  /// start another.
  Completer<void>? pendingAuthorization;

  /// Awaited before [inspect] answers, so a test can hold the classification
  /// open and act while it is suspended.
  Completer<void>? pendingInspection;

  /// Awaited before [readSeeds] answers.
  Completer<void>? pendingRead;

  /// Awaited before [prepare] answers, after the call was recorded, so a test
  /// can hold a submitted preparation open and act while it is suspended.
  Completer<void>? pendingPreparation;

  @override
  Future<LegacyInspection> inspect() async {
    calls.add('inspect');
    if (pendingInspection case final pending?) await pending.future;
    if (inspectFailure case final failure?) throw failure;
    return inspection;
  }

  @override
  Future<LegacyPreparation> prepare() async {
    calls.add('prepare');
    if (pendingPreparation case final pending?) await pending.future;
    if (prepareFailure case final failure?) throw failure;
    return preparation;
  }

  @override
  Future<LegacyAuthorization> authorize(String pin) async {
    calls.add('authorize');
    pins.add(pin);
    if (pendingAuthorization case final pending?) await pending.future;
    if (authorizeFailure case final failure?) throw failure;
    return authorization;
  }

  @override
  Future<LegacySeedInventory> readSeeds(String grant) async {
    calls.add('readSeeds');
    grants.add(grant);
    if (pendingRead case final pending?) await pending.future;
    if (readFailure case final failure?) throw failure;
    return LegacySeedInventory(seeds: seeds, unreadable: unreadableSeeds);
  }

  @override
  Future<void> lock() async {
    calls.add('lock');
    if (lockFailure case final failure?) throw failure;
  }
}

/// Opens the rescue over [transport], exactly as `LegacyRescue.open` does on a
/// device.
@useResult
Future<Result<LegacyRescueAdmission, LegacyRescueFailure>>
openLegacyRescueForTest(
  LegacyRescueTransport transport, {
  LegacyRescueCancellation? cancellation,
}) => LegacyRescue.openWith(transport, cancellation: cancellation);
