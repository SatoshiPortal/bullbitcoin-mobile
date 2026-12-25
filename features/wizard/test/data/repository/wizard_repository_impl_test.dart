import 'dart:convert';

import 'package:preferences/preferences.dart';
import 'package:wizard/src/data/datasource/wizard_local_datasource.dart';
import 'package:wizard/src/data/repository/wizard_repository_impl.dart';
import 'package:wizard/src/domain/entity/wizard_choices.dart';
import 'package:wizard/src/domain/entity/wizard_server_choice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

WizardRepositoryImpl _build() =>
    WizardRepositoryImpl(WizardLocalDatasourceImpl());

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('unknown version does not erase a pending privacy choice', () async {
    SharedPreferences.setMockInitialValues({
      'wizard_pending_version': kCurrentWizardVersion + 1,
      'wizard_pending_screen_privacy': false,
    });
    await expectLater(_build().readPending(), throwsFormatException);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('wizard_pending_screen_privacy'), isFalse);
  });

  test(
    'unknown version preserves a reporting refusal, not other choices',
    () async {
      SharedPreferences.setMockInitialValues({
        'wizard_pending_version': kCurrentWizardVersion + 1,
        'wizard_pending_error_reporting': false,
        'wizard_pending_currency': 'CAD',
      });
      final repo = _build();
      for (var attempt = 0; attempt < 2; attempt++) {
        final pending = await repo.readPending();
        expect(pending?.reportingConsent, isFalse);
        expect(pending?.touched, {WizardField.reportingConsent});
      }
    },
  );

  test('rejects a pending payload with an invalid storage type', () async {
    SharedPreferences.setMockInitialValues({'wizard_pending_payload': true});
    await expectLater(_build().readPending(), throwsFormatException);
  });

  test('privacy false survives staging alongside network', () async {
    final repo = _build();
    await repo.savePending(
      const WizardChoices().copyWith(
        network: Environment.testnet,
        screenPrivacy: false,
      ),
    );
    final pending = await repo.readPending();
    expect(pending?.screenPrivacy, isFalse);
    expect(
      pending?.touched,
      containsAll([WizardField.network, WizardField.screenPrivacy]),
    );
    await repo.clearPendingNetwork();
    final after = await repo.readPending();
    expect(after?.screenPrivacy, isFalse);
    expect(after?.touched, {WizardField.screenPrivacy});
  });

  test(
    'the data backup choice survives staging and the network clearing',
    () async {
      final repo = _build();
      await repo.savePending(
        const WizardChoices().copyWith(
          network: Environment.testnet,
          dataBackup: true,
        ),
      );
      final pending = await repo.readPending();
      expect(pending?.dataBackup, isTrue);
      expect(
        pending?.touched,
        containsAll([WizardField.network, WizardField.dataBackup]),
      );
      await repo.clearPendingNetwork();
      final after = await repo.readPending();
      expect(after?.dataBackup, isTrue);
      expect(after?.touched, {WizardField.dataBackup});
    },
  );

  test('an explicit network survives staging and clearing', () async {
    final repo = _build();
    await repo.savePending(
      const WizardChoices().copyWith(network: Environment.testnet),
    );
    final pending = await repo.readPending();
    expect(pending?.network, Environment.testnet);
    expect(pending?.touched, contains(WizardField.network));
    await repo.clearPending();
    expect(await repo.readPending(), isNull);
  });

  test(
    'network privacy choices round-trip and clear their stored keys',
    () async {
      await _build().savePending(
        const WizardChoices().copyWith(
          electrumServer: WizardServerChoice.tryCreate(
            ' electrum.example:50001 ',
            enableSsl: false,
          ),
          mempoolServer: WizardServerChoice.tryCreate(
            ' mempool.example ',
            enableSsl: true,
          ),
        ),
      );
      final repo = _build();
      final pending = await repo.readPending();
      expect(pending?.touched, {
        WizardField.electrumServer,
        WizardField.mempoolServer,
      });
      expect(pending?.electrumServer?.url, 'electrum.example:50001');
      expect(pending?.electrumServer?.enableSsl, isFalse);
      expect(pending?.mempoolServer?.url, 'mempool.example');
      expect(pending?.mempoolServer?.enableSsl, isTrue);

      final prefs = await SharedPreferences.getInstance();
      const payload = 'wizard_pending_payload';
      expect(prefs.getKeys(), {payload});
      expect(prefs.containsKey('wizard_pending_tor_transport'), isFalse);
      await repo.clearPending();
      expect(prefs.containsKey(payload), isFalse);
      expect(await repo.readPending(), isNull);
    },
  );

  for (final legacyMode in <Object>['snowflake', 'unknown-mode', false]) {
    test(
      'ignores a legacy Tor value ($legacyMode) alongside Mempool',
      () async {
        SharedPreferences.setMockInitialValues({
          'wizard_pending_version': kCurrentWizardVersion,
          'wizard_pending_tor_transport': legacyMode,
          'wizard_pending_mempool_url': 'mempool.example',
          'wizard_pending_mempool_ssl': false,
        });
        final pending = await _build().readPending();
        expect(pending?.touched, {WizardField.mempoolServer});
        expect(pending?.mempoolServer?.url, 'mempool.example');
        expect(pending?.mempoolServer?.enableSsl, isFalse);
      },
    );
  }

  test('a legacy Tor-only payload is not a pending wizard choice', () async {
    SharedPreferences.setMockInitialValues({
      'wizard_pending_version': kCurrentWizardVersion,
      'wizard_pending_tor_transport': 'snowflake',
    });
    expect(await _build().readPending(), isNull);
  });

  test('does not discard a staged network from an unknown version', () async {
    SharedPreferences.setMockInitialValues({
      'wizard_pending_version': kCurrentWizardVersion + 1,
      'wizard_pending_network': 'regtest',
    });
    await expectLater(_build().readPending(), throwsFormatException);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('wizard_pending_network'), 'regtest');
  });

  test(
    'stages exchange choice in the existing versioned preferences',
    () async {
      await _build().savePending(
        const WizardChoices(
          exchangeAccess: false,
          touched: {WizardField.exchangeAccess},
        ),
      );
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('wizard_pending_payload') ?? '{}'), {
        'version': kCurrentWizardVersion,
        'exchange': false,
      });
    },
  );

  test('background tasks choice survives a round trip', () async {
    final repo = _build();
    await repo.savePending(
      const WizardChoices().copyWith(backgroundTasks: false),
    );
    final choices = await repo.readPending();
    expect(choices?.backgroundTasks, isFalse);
    expect(choices?.touched, {WizardField.backgroundTasks});
    await repo.clearPending();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('wizard_pending_background_tasks'), isNull);
  });

  test('a detected background state is shown, never staged', () async {
    final repo = _build();
    await repo.savePending(
      const WizardChoices().copyWithSilent(backgroundTasks: false),
    );
    expect(await repo.readPending(), isNull);
  });

  group('exchange choice', () {
    test('confirmed default is staged even without toggling', () async {
      final repo = _build();
      await repo.savePending(
        const WizardChoices().copyWith(confirmExchange: true),
      );
      final choices = await repo.readPending();
      expect(choices?.exchangeAccess, isTrue);
      expect(choices?.touched, contains(WizardField.exchangeAccess));
    });

    test('confirmed disabled choice survives a round trip', () async {
      final repo = _build();
      await repo.savePending(
        const WizardChoices(
          exchangeAccess: false,
          touched: {WizardField.exchangeAccess},
        ),
      );
      final choices = await repo.readPending();
      expect(choices?.exchangeAccess, isFalse);
      expect(choices?.touched, contains(WizardField.exchangeAccess));
    });

    test(
      'old version 1 pending remains readable without exchange choice',
      () async {
        SharedPreferences.setMockInitialValues({
          'wizard_pending_version': 1,
          'wizard_pending_error_reporting': false,
        });
        final choices = await _build().readPending();
        expect(choices?.reportingConsent, isFalse);
        expect(choices?.touched, isNot(contains(WizardField.exchangeAccess)));
      },
    );
  });

  group('isComplete / markComplete', () {
    test('isComplete is false on a fresh prefs store', () async {
      expect(await _build().isComplete(), isFalse);
    });

    test('isComplete is true after markComplete', () async {
      final repo = _build();
      await repo.markComplete();
      expect(await repo.isComplete(), isTrue);
    });

    test('isComplete is false when stored version below current', () async {
      SharedPreferences.setMockInitialValues({
        'wizard_completed_version': kCurrentWizardVersion - 1,
      });
      expect(await _build().isComplete(), isFalse);
    });
  });

  group('savePending — only touched fields persist', () {
    test('untouched choices write nothing (no version tag)', () async {
      await _build().savePending(const WizardChoices());
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('wizard_pending_language'), isNull);
      expect(prefs.getString('wizard_pending_theme_mode'), isNull);
      expect(prefs.getString('wizard_pending_currency'), isNull);
      expect(prefs.getBool('wizard_pending_error_reporting'), isNull);
      expect(prefs.getInt('wizard_pending_version'), isNull);
    });

    test('writes only fields the user touched (with version tag)', () async {
      const choices = WizardChoices(
        language: Language.franceFrench,
        themeMode: AppThemeMode.dark,
        touched: {WizardField.language},
      );
      final repo = _build();
      await repo.savePending(choices);
      final read = await repo.readPending();
      expect(read?.language, Language.franceFrench);
      expect(read?.touched, {WizardField.language});
    });

    test(
      'new payload supersedes legacy fields without resurrecting them',
      () async {
        SharedPreferences.setMockInitialValues({
          'wizard_pending_version': 1,
          'wizard_pending_language': 'franceFrench',
          'wizard_pending_currency': 'EUR',
        });
        final repo = _build();
        await repo.savePending(
          const WizardChoices(
            themeMode: AppThemeMode.dark,
            touched: {WizardField.themeMode},
          ),
        );
        expect((await repo.readPending())?.touched, {WizardField.themeMode});
        await repo.clearPending();
        expect(await repo.readPending(), isNull);
      },
    );
  });

  group('readPending — version invalidation', () {
    test('returns null when nothing has been staged', () async {
      expect(await _build().readPending(), isNull);
    });

    test('round-trips touched fields', () async {
      const c = WizardChoices(
        language: Language.franceFrench,
        defaultCurrency: 'CAD',
        reportingConsent: true,
        touched: {
          WizardField.language,
          WizardField.defaultCurrency,
          WizardField.reportingConsent,
        },
      );
      final repo = _build();
      await repo.savePending(c);
      final read = await repo.readPending();
      expect(read, isNotNull);
      expect(read!.language, Language.franceFrench);
      expect(read.defaultCurrency, 'CAD');
      expect(read.reportingConsent, true);
      expect(read.touched, {
        WizardField.language,
        WizardField.defaultCurrency,
        WizardField.reportingConsent,
      });
    });

    test('invalidates pending blob from a stale wizard version', () async {
      SharedPreferences.setMockInitialValues({
        'wizard_pending_version': kCurrentWizardVersion - 1,
        'wizard_pending_language': 'franceFrench',
        'wizard_pending_theme_mode': 'dark',
      });
      expect(await _build().readPending(), isNull);
      expect(await _build().readPending(), isNull);
    });
  });
}
