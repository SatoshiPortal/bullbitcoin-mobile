import 'package:flutter_test/flutter_test.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/presentation/bloc/wizard_bloc.dart';

import '../../wizard_test_support.dart';

void main() {
  for (final (field, address, ssl, pick, server) in [
    (
      WizardField.electrumServer,
      'electrum.example:50001',
      false,
      WizardEvent.electrumServerPicked,
      (WizardChoices choices) => choices.electrumServer,
    ),
    (
      WizardField.mempoolServer,
      'mempool.example',
      true,
      WizardEvent.mempoolServerPicked,
      (WizardChoices choices) => choices.mempoolServer,
    ),
  ]) {
    test('${field.name} stores the trimmed address and TLS choice', () async {
      final bloc = buildWizardBloc(FakeWizardRepository(), FakePermissions());
      addTearDown(bloc.close);
      final changed = bloc.stream.firstWhere(
        (state) => state.choices.touched.contains(field),
      );
      bloc.add(pick(' $address \t', ssl));

      final choices = (await changed).choices;
      expect(choices.touched, {field});
      expect(server(choices)?.url, address);
      expect(server(choices)?.enableSsl, ssl);
    });

    test('${field.name} does not stage a blank address', () async {
      final repository = FakeWizardRepository();
      final bloc = buildWizardBloc(repository, FakePermissions());
      addTearDown(bloc.close);
      final completed = bloc.stream.firstWhere(
        (state) => state.completion == WizardCompletion.starting,
      );
      bloc.add(pick(' \t', ssl));
      bloc.add(const WizardEvent.completed());
      await completed;

      expect(repository.pending?.touched, isEmpty);
      expect(repository.pending, isNotNull);
      expect(server(bloc.state.choices), isNull);
    });
  }
}
