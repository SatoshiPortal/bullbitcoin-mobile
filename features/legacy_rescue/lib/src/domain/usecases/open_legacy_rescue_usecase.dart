import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';

/// Opens the terminal rescue over the previous install's storage.
final class OpenLegacyRescueUsecase {
  final LegacyRescueRepository _repository;

  const OpenLegacyRescueUsecase(this._repository);

  @useResult
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> execute() async {
    try {
      return await _repository.open();
    } on Exception {
      // The port crosses the native boundary; nothing it throws may crash the
      // only screen this cohort can reach.
      return const Err(LegacyRescueUnexpectedFailure());
    }
  }
}
