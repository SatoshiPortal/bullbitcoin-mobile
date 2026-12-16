import 'package:flutter_test/flutter_test.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/usecase/apply_pending_data_backup_usecase.dart';

import '../../wizard_test_support.dart';

void main() {
  late FakeWizardRepository repository;
  late List<bool> applied;

  setUp(() {
    repository = FakeWizardRepository();
    applied = [];
  });

  ApplyPendingDataBackupUsecase usecase({bool stores = true}) =>
      ApplyPendingDataBackupUsecase(
        wizardRepository: repository,
        apply: (enabled) async {
          applied.add(enabled);
          return stores;
        },
      );

  test('nothing staged applies nothing', () async {
    expect(await usecase().execute(), isTrue);
    expect(applied, isEmpty);
  });

  test('another staged field alone applies nothing', () async {
    repository.pending = const WizardChoices(
      touched: {WizardField.screenPrivacy},
    );
    expect(await usecase().execute(), isTrue);
    expect(applied, isEmpty);
    expect(repository.pending, isNotNull);
  });

  test('a staged choice is stored once, then forgotten', () async {
    repository.pending = const WizardChoices(
      dataBackup: true,
      touched: {WizardField.dataBackup},
    );
    expect(await usecase().execute(), isTrue);
    expect(applied, [true]);
    expect(repository.pending, isNull);
  });

  test('the other staged fields are kept', () async {
    repository.pending = const WizardChoices(
      dataBackup: true,
      touched: {WizardField.dataBackup, WizardField.electrumServer},
    );
    expect(await usecase().execute(), isTrue);
    expect(repository.pending?.touched, {WizardField.electrumServer});
    expect(repository.pending?.dataBackup, isFalse);
  });

  test('a write that fails keeps the choice for the next launch', () async {
    repository.pending = const WizardChoices(
      dataBackup: true,
      touched: {WizardField.dataBackup},
    );
    expect(await usecase(stores: false).execute(), isFalse);
    expect(repository.pending?.touched, {WizardField.dataBackup});
    expect(repository.pending?.dataBackup, isTrue);
  });
}
