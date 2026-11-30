import 'package:bull_reporting/statistics.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/repository/wizard_repository.dart';

class SavePendingWizardChoicesUsecase {
  SavePendingWizardChoicesUsecase({required this._repository});

  final WizardRepository _repository;

  Future<void> execute(WizardChoices choices) async {
    if (!await Statistics.instance.finishConsentWrite()) {
      throw Exception('Could not persist statistics consent');
    }
    await _repository.savePending(choices);
  }
}
