import 'package:flutter_test/flutter_test.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/usecase/save_pending_wizard_choices_usecase.dart';

import '../../wizard_test_support.dart';

void main() {
  test('statistics is saved only for a wizard choice', () async {
    final repository = FakeWizardRepository();
    final writes = <bool>[];
    final save = SavePendingWizardChoicesUsecase(
      repository: repository,
      saveStatisticsConsent: (value) async {
        writes.add(value);
        return true;
      },
    );
    await save.execute(const WizardChoices(statisticsConsent: true));
    expect(writes, isEmpty);
    await save.execute(const WizardChoices().copyWith(statisticsConsent: true));
    await save.execute(
      const WizardChoices().copyWith(statisticsConsent: false),
    );
    expect(writes, [true, false]);
  });

  test('a failed statistics opt-out does not hand off to startup', () async {
    final repository = FakeWizardRepository();
    final save = SavePendingWizardChoicesUsecase(
      repository: repository,
      saveStatisticsConsent: (_) async => false,
    );
    final choices = const WizardChoices().copyWith(
      statisticsConsent: false,
      reportingConsent: const ConsentValue(true),
    );
    await expectLater(save.execute(choices), throwsException);
    expect(repository.pending, isNull);
  });
}
