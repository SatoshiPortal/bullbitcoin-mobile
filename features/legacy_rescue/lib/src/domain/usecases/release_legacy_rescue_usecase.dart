import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';

/// Ends the rescue session when the app leaves the foreground or the terminal
/// screen goes away.
final class ReleaseLegacyRescueUsecase {
  final LegacyRescueRepository _repository;

  const ReleaseLegacyRescueUsecase(this._repository);

  @useResult
  Future<Result<void, LegacyRescueFailure>> execute() async {
    try {
      return await _repository.close();
    } on Exception {
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }
}
