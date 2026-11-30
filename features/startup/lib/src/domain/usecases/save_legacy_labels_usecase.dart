import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Writes the validated annotations-only export to a user-chosen file.
final class SaveLegacyLabelsUsecase {
  final LegacyLabelsSavePort _port;

  const SaveLegacyLabelsUsecase(this._port);

  @useResult
  Future<Result<void, LegacyRescueFailure>> execute() async {
    try {
      return await _port.save();
    } on Exception {
      return const Err(LegacyRescueLabelsUnavailableFailure());
    }
  }
}
