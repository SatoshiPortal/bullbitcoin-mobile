import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wizard/src/data/datasource/wizard_local_datasource.dart';
import 'package:wizard/src/data/repository/wizard_repository_impl.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/entity/wizard_server_choice.dart';
import 'package:wizard/src/domain/repository/wizard_repository.dart';
import 'package:wizard/src/domain/usecase/apply_pending_network_privacy_usecase.dart';

class _MockWizardRepository extends Mock implements WizardRepository {}

const _values = {
  WizardField.electrumServer: ('electrum.example:50001', false),
  WizardField.mempoolServer: ('mempool.example', true),
};

WizardChoices _choices(Set<WizardField> touched) => WizardChoices(
  defaultCurrency: 'CAD',
  electrumServer: WizardServerChoice.tryCreate(
    'electrum.example:50001',
    enableSsl: false,
  ),
  mempoolServer: WizardServerChoice.tryCreate(
    'mempool.example',
    enableSsl: true,
  ),
  touched: touched,
);

WizardRepositoryImpl _openRepository() =>
    WizardRepositoryImpl(WizardLocalDatasourceImpl());

ApplyPendingNetworkPrivacyUsecase _build(
  WizardRepository repository,
  bool Function(WizardField, Object) apply,
) => ApplyPendingNetworkPrivacyUsecase(
  wizardRepository: repository,
  applyElectrumServer: (url, {required enableSsl}) async =>
      apply(WizardField.electrumServer, (url, enableSsl)),
  applyMempoolServer: (url, {required enableSsl}) async =>
      apply(WizardField.mempoolServer, (url, enableSsl)),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'clearnet application leaves onion choices untouched for the owner session',
    () async {
      final repo = _openRepository();
      final onion = WizardServerChoice.tryCreate(
        'private.onion:50001',
        enableSsl: false,
      );
      await repo.savePending(
        _choices({WizardField.mempoolServer}).copyWith(electrumServer: onion),
      );
      final calls = <WizardField>[];
      final useCase = _build(repo, (field, _) {
        calls.add(field);
        return true;
      });
      expect(await useCase.execute(skipOnion: true), isEmpty);
      expect(calls, [WizardField.mempoolServer]);
      final pending = await repo.readPending();
      expect(pending?.touched, {WizardField.electrumServer});
      expect(pending?.electrumServer?.url, onion?.url);
    },
  );

  for (final field in _values.keys) {
    test('${field.name} applies alone and clears pending', () async {
      final repo = _openRepository();
      await repo.savePending(_choices({field}));
      final calls = <(WizardField, Object)>[];
      final apply = _build(repo, (field, value) {
        calls.add((field, value));
        return true;
      });

      expect(await apply.execute(), isEmpty);
      expect(calls, [(field, _values[field])]);
      expect(await repo.readPending(), isNull);
    });

    test(
      '${field.name} remains pending on failure and retries alone',
      () async {
        final repo = _openRepository();
        await repo.savePending(_choices(_values.keys.toSet()));
        final calls = <(WizardField, Object)>[];
        final apply = _build(repo, (attempted, value) {
          calls.add((attempted, value));
          return attempted != field;
        });

        expect(await apply.execute(), {field});
        expect(
          calls,
          unorderedEquals([
            for (final item in _values.entries) (item.key, item.value),
          ]),
        );
        expect((await repo.readPending())?.touched, {field});

        calls.clear();
        final nextLaunch = _openRepository();
        final retry = _build(nextLaunch, (field, value) {
          calls.add((field, value));
          return true;
        });
        expect(await retry.execute(), isEmpty);
        expect(calls, [(field, _values[field])]);
        expect(await nextLaunch.readPending(), isNull);
      },
    );
  }

  test('success removes the privacy keys from the remaining blob', () async {
    final repo = _openRepository();
    await repo.savePending(
      _choices({WizardField.defaultCurrency, ..._values.keys}),
    );
    final prefs = await SharedPreferences.getInstance();
    const payload = 'wizard_pending_payload';
    final initial = jsonDecode(prefs.getString(payload) ?? '{}');
    expect(initial, containsPair('electrumUrl', 'electrum.example:50001'));
    expect(initial, containsPair('mempoolUrl', 'mempool.example'));

    final calls = <(WizardField, Object)>[];
    final apply = _build(repo, (field, value) {
      calls.add((field, value));
      return true;
    });
    expect(await apply.execute(), isEmpty);
    expect(
      calls,
      unorderedEquals([
        for (final entry in _values.entries) (entry.key, entry.value),
      ]),
    );

    final remaining = await _openRepository().readPending();
    expect(remaining?.touched, {WizardField.defaultCurrency});
    expect(remaining?.defaultCurrency, 'CAD');
    expect(remaining?.electrumServer, isNull);
    expect(remaining?.mempoolServer, isNull);
    expect(jsonDecode(prefs.getString(payload) ?? '{}'), {
      'version': 1,
      'currency': 'CAD',
    });
  });

  test(
    'an applier exception retains the field and preserves other choices',
    () async {
      final repo = _openRepository();
      await repo.savePending(
        _choices({
          WizardField.defaultCurrency,
          WizardField.mempoolServer,
          WizardField.electrumServer,
        }),
      );
      final calls = <WizardField>[];
      final apply = _build(repo, (field, _) {
        calls.add(field);
        if (field == WizardField.mempoolServer) throw Exception('Unavailable');
        return true;
      });

      expect(await apply.execute(), {WizardField.mempoolServer});
      expect(
        calls,
        unorderedEquals([
          WizardField.mempoolServer,
          WizardField.electrumServer,
        ]),
      );
      final pending = await repo.readPending();
      expect(pending?.touched, {
        WizardField.defaultCurrency,
        WizardField.mempoolServer,
      });
      expect(pending?.defaultCurrency, 'CAD');
      expect(pending?.mempoolServer?.url, 'mempool.example');
      expect(pending?.electrumServer, isNull);
    },
  );

  for (final (description, pending) in [
    ('nothing is staged', null),
    (
      'only an unrelated choice is touched',
      _choices({WizardField.defaultCurrency}),
    ),
  ]) {
    test('short-circuits when $description', () async {
      final repo = _MockWizardRepository();
      when(() => repo.readPending()).thenAnswer((_) async => pending);
      final apply = _build(repo, (field, _) => fail('Applied ${field.name}'));

      expect(await apply.execute(), isEmpty);
      verify(() => repo.readPending()).called(1);
      verifyNoMoreInteractions(repo);
    });
  }
}
