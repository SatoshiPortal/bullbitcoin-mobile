import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';

/// Captures the authoritative labels snapshot's safe count and revision.
final class ReadLegacyLabelsSnapshotUsecase {
  final LegacyLabelsSnapshotPort _port;

  const ReadLegacyLabelsSnapshotUsecase(this._port);

  @useResult
  Future<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>>
  execute() async {
    try {
      return await _port.capture();
    } on Exception {
      return const Err(LegacyRescueLabelsSnapshotUnavailableFailure());
    }
  }
}
