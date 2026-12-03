import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_backup.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';

/// Submits the historical PIN and reads the recovery phrases it protects.
final class RevealLegacyRescueUsecase {
  final LegacyRescueRepository _repository;

  const RevealLegacyRescueUsecase(this._repository);

  /// [pin] is ephemeral: it reaches the port for this call only and is never
  /// stored, emitted or logged.
  @useResult
  Future<Result<LegacyRescueBackup, LegacyRescueFailure>> execute(
    String pin,
  ) async {
    try {
      return await _repository.reveal(pin);
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }
}
