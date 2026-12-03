import 'dart:async';

import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/data/legacy_rescue_channel.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/data/legacy_store_claim.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/public/legacy_rescue.dart';

/// A scripted stand-in for the native legacy channel.
///
/// It speaks the same typed transport the device build uses, so a test
/// exercises the real admission mapping, the real failure mapping and the real
/// seed parsing. Responses are plain fields: set them before the call that
/// reads them, and inspect [calls] to see what crossed the seam.
final class FakeLegacyRescueTransport implements LegacyRescueTransport {
  /// Returned by [inspect]; replace to script another classification.
  LegacyInspection inspection = const LegacyInspection(
    format: LegacyStoreFormat.esp,
    sourcePresent: true,
    priorStoreHint: true,
  );

  /// Returned by [prepare].
  LegacyPreparation preparation = const LegacyPreparation(
    format: LegacyStoreFormat.esp,
    pinRequired: true,
    seedCount: 1,
    retryAfter: Duration.zero,
    preparation: 1,
  );

  int _nextPreparation = 0;
  final Set<int> _livePreparations = {};
  final List<int> revealPreparations = [];
  final List<int> lockedPreparations = [];

  /// The status [reveal] answers with. Swapping it between calls scripts a
  /// wrong PIN followed by a right one.
  LegacyRevealStatus revealStatus = LegacyRevealStatus.authorized;

  /// The wait a refused reveal reports.
  Duration revealRetryAfter = Duration.zero;

  Map<String, String> _seeds = const {};

  /// Returned by [reveal], keyed by its stored `seed_<fingerprint>` name.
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
      preparation: preparation.preparation,
    );
  }

  /// Seed names the native read could not open, reported by fingerprint.
  ///
  /// They count toward the prepared inventory, so a test that scripts one also
  /// sets [preparation] to the matching `seedCount`.
  List<String> unreadableSeeds = const [];

  /// Whether a whole layout of the scripted store could not be opened.
  bool incomplete = false;

  /// The native code the named method raises, when set. Tests script a failure
  /// by code: the exception type is internal, the fixed codes are the seam.
  String? inspectFailureCode;
  String? unclaimedFailureCode;

  /// Returned by [unclaimed].
  bool untouched = true;
  String? prepareFailureCode;
  String? revealFailureCode;
  String? lockFailureCode;

  /// Binary decoding failures occur below the transport's typed replies.
  Error? prepareDecodingError;

  /// Every method called, in order.
  final List<String> calls = [];

  /// Every PIN submitted, in order. Test input only.
  final List<String> pins = [];

  /// Awaited before [reveal] answers, so a test can hold one call open and
  /// start another.
  Completer<void>? pendingReveal;

  /// Awaited before [lock] answers, so a test can hold concurrent closes open.
  Completer<void>? pendingLock;

  /// Awaited before [inspect] answers, so a test can hold the classification
  /// open and act while it is suspended.
  Completer<void>? pendingInspection;

  /// Awaited before [prepare] answers, after the call was recorded, so a test
  /// can hold a submitted preparation open and act while it is suspended.
  Completer<void>? pendingPreparation;

  @override
  Future<LegacyInspection> inspect() async {
    calls.add('inspect');
    if (pendingInspection case final pending?) await pending.future;
    if (inspectFailureCode case final code?) throw LegacyRescueException(code);
    return inspection;
  }

  @override
  Future<bool> unclaimed() async {
    calls.add('unclaimed');
    if (unclaimedFailureCode case final code?) {
      throw LegacyRescueException(code);
    }
    return untouched;
  }

  @override
  Future<LegacyPreparation> prepare() async {
    calls.add('prepare');
    if (pendingPreparation case final pending?) await pending.future;
    if (prepareDecodingError case final error?) {
      await invokeLegacyRescueChannel(() async => throw error);
    }
    if (prepareFailureCode case final code?) throw LegacyRescueException(code);
    final handle = ++_nextPreparation;
    _livePreparations.add(handle);
    return LegacyPreparation(
      format: preparation.format,
      pinRequired: preparation.pinRequired,
      seedCount: preparation.seedCount,
      retryAfter: preparation.retryAfter,
      preparation: handle,
    );
  }

  @override
  Future<LegacyRevealReply> reveal(String pin, int preparation) async {
    calls.add('reveal');
    if (!_livePreparations.contains(preparation)) {
      throw const LegacyRescueException('denied');
    }
    revealPreparations.add(preparation);
    pins.add(pin);
    if (pendingReveal case final pending?) await pending.future;
    if (revealFailureCode case final code?) throw LegacyRescueException(code);
    if (revealStatus != LegacyRevealStatus.authorized) {
      return LegacyRevealReply(
        status: revealStatus,
        retryAfter: revealRetryAfter,
      );
    }
    return LegacyRevealReply(
      status: revealStatus,
      seeds: seeds,
      unreadable: unreadableSeeds,
      incomplete: incomplete,
    );
  }

  @override
  Future<void> lock(int preparation) async {
    calls.add('lock');
    if (pendingLock case final pending?) await pending.future;
    if (lockFailureCode case final code?) throw LegacyRescueException(code);
    if (!_livePreparations.remove(preparation)) {
      throw const LegacyRescueException('denied');
    }
    lockedPreparations.add(preparation);
  }
}

/// A scripted stand-in for the app's preference record.
final class FakeLegacyStoreClaim implements LegacyStoreClaim {
  /// How many times the record was written.
  int records = 0;

  /// Thrown by [record], when set.
  Exception? failure;

  @override
  Future<bool> record() async {
    if (failure case final error?) throw error;
    records++;
    return true;
  }
}

/// Opens the rescue over [transport], exactly as `LegacyRescue.open` does on a
/// device.
@useResult
Future<Result<LegacyStoreAdmission, LegacyRescueFailure>>
openLegacyRescueForTest(
  LegacyRescueTransport transport, {
  LegacyRescueCancellation? cancellation,
}) => LegacyRescue.openWith(transport, cancellation: cancellation);
