import 'package:bull_logger/bull_logger.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/repository/wizard_repository.dart';

/// Writes the Data backup switch staged in the wizard to the module that owns
/// it, once that module exists. [apply] reports whether the switch was
/// stored; a failure keeps the choice staged for the next launch.
final class ApplyPendingDataBackupUsecase {
  final WizardRepository _wizardRepository;
  final Future<bool> Function(bool enabled) _apply;

  const ApplyPendingDataBackupUsecase({
    required this._wizardRepository,
    required this._apply,
  });

  /// True when nothing was left pending.
  Future<bool> execute() async {
    final choices = await _wizardRepository.readPending();
    if (choices == null || !choices.touched.contains(WizardField.dataBackup)) {
      return true;
    }
    var applied = false;
    try {
      applied = await _apply(choices.dataBackup);
    } on Exception {
      applied = false;
    }
    if (!applied) {
      log.warning('Wizard choice "dataBackup" could not be applied');
      return false;
    }
    final remaining = choices.touched.difference({WizardField.dataBackup});
    if (remaining.isEmpty) {
      await _wizardRepository.clearPending();
    } else {
      await _wizardRepository.savePending(
        choices.copyWith(clearDataBackup: true),
      );
    }
    return true;
  }
}
