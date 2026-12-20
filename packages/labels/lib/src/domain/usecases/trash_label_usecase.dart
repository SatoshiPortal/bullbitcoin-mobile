import 'package:bull_logger/bull_logger.dart';
import 'package:labels/src/domain/label_failure.dart';
import 'package:labels/src/domain/labels_repository_port.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

class TrashLabelUsecase {
  final LabelsRepositoryPort _labelRepository;

  TrashLabelUsecase({required this._labelRepository});

  @useResult
  Future<Result<void, LabelFailure>> execute(int id) async {
    try {
      await _labelRepository.trash(id);
      return const Ok(null);
    } catch (e, st) {
      // Keep the technical reason in the logs; the failure carries only the
      // logged-only reason and the UI maps it to a generic message.
      log.severe(
        message: 'Failed to trash label $id',
        error: e.runtimeType,
        trace: st,
      );
      return Err(LabelUnexpectedFailure('${e.runtimeType}'));
    }
  }
}
