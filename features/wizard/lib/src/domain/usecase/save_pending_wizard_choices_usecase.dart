import 'package:bull_reporting/statistics.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/repository/wizard_repository.dart';

final class SavePendingWizardChoicesUsecase {
  SavePendingWizardChoicesUsecase({
    required this._repository,
    Future<bool> Function(bool)? saveStatisticsConsent,
  }) : _saveStatisticsConsent =
           saveStatisticsConsent ?? Statistics.instance.setEnabled;

  final WizardRepository _repository;
  final Future<bool> Function(bool) _saveStatisticsConsent;

  Future<void> execute(WizardChoices choices) async {
    // Statistics owns its marker; only Crash reports is staged for Preferences.
    // A failed opt-out must keep the wizard open rather than let init read ON.
    if (choices.touched.contains(WizardField.statisticsConsent) &&
        !await _saveStatisticsConsent(choices.statisticsConsent)) {
      throw Exception('Could not persist statistics consent');
    }
    await _repository.savePending(choices);
  }
}
