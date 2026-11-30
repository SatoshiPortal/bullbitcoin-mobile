import 'dart:math';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_monitoring.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_backup_policy.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_ceremony.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/backup_metadata_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_session_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/passkey_authenticator_port.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/delete_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/export_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_vault_session_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/passkey_ceremony_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/pick_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/read_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_presentation.dart';
import 'package:bull_recoverbull/src/ui/pages/password_input_page.dart';
import 'package:bull_recoverbull/src/ui/pages/v2_create_passkey_page.dart';
import 'package:bull_recoverbull/src/ui/pages/vault_completed_pages.dart';
import 'package:bull_recoverbull/src/ui/recoverbull_flow_navigator.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:convert/convert.dart' as convert;
import 'package:file_system/file_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_privacy/screen_privacy.dart';

const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

final _context = VaultContext(
  fingerprint: Fingerprint('73c5da0a'),
  network: BitcoinNetwork.regtest,
  hasPassphrase: true,
);

final _settings = BackupSettings(
  server: Uri.parse('http://fixture.onion'),
  permissionGranted: true,
  monitoringEnabled: true,
  generation: 1,
);

Widget _app(
  Widget child, {
  String? locale,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: ThemeData(
    extensions: brightness == Brightness.light
        ? testBullExtensions
        : bullUiExtensions(
            colors: testBullTheme,
            brightness: Brightness.dark,
            typography: testBullTypography,
          ),
  ),
  localizationsDelegates: RecoverBullFeature.localizationsDelegates,
  supportedLocales: RecoverBullLocalizations.supportedLocales,
  locale: locale == null ? null : Locale(locale),
  home: child,
);

Widget _host({
  required RecoverBullFlow flow,
  required VaultFlowPresentation presentation,
  required Widget page,
  String? locale,
}) => _app(
  RecoverBullFlowHost(
    flow: flow,
    presentation: presentation,
    page: page,
    copiedMessage: 'Copied',
    onTestVault: () {},
    onFinished: () {},
  ),
  locale: locale,
);

/// Lays pages out on a phone-sized screen (Pixel 5), as on a device.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

VaultFlowCubit _cubit({bool passkeyAvailable = false, _Fixture? fixture}) =>
    VaultFlowCubit(
      ManageBackupSettingsUsecase(
        fixture?.metadata ?? _Metadata(<String>[], _settings),
        const VaultStorageFailure(),
      ),
      (
        pick: PickVaultUsecase(_Files(<String>[])),
        list: ListDriveVaultsUsecase(_Drive()),
        select: ReadDriveVaultUsecase(_Drive()),
        delete: DeleteDriveVaultUsecase(_Drive()),
        export: ExportDriveVaultUsecase(_Files(<String>[]), _Drive()),
      ),
      fixture?.session,
      CompleteVaultUsecase(
        TestVaultUsecase(fixture?.vaults ?? _Vaults(<String>[]), _Wallets()),
        RestoreVaultUsecase(fixture?.vaults ?? _Vaults(<String>[]), _Wallets()),
        fixture?.metadata ?? _Metadata(<String>[], _settings),
        fixture?.monitoring ?? _Monitoring(<String>[]),
      ),
      unavailable: const VaultStorageFailure(),
      passkeyAvailable: passkeyAvailable,
    );

VaultFlowPresentation _presentation(
  VaultFlowCubit cubit, {
  bool hasPassphrase = false,
}) => VaultFlowPresentation(
  cubit,
  const Ok(BitcoinNetwork.regtest),
  null,
  defaultHasPassphrase: hasPassphrase,
);

Future<void> _dispose(
  WidgetTester tester,
  VaultFlowPresentation presentation,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await presentation.close();
}

void main() {
  setUp(() {
    ScreenCaptureProtection.instance.enabledByUser = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (_) async => true);
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null),
  );

  group('v1 passkey offer', () {
    testWidgets('hidden when a passkey ceremony is unavailable', (
      tester,
    ) async {
      _phone(tester);
      final presentation = _presentation(_cubit(passkeyAvailable: false));
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      expect(find.text('Pick a password instead'), findsOneWidget);
      expect(find.text('Use a passkey instead'), findsNothing);
      await _dispose(tester, presentation);
    });

    for (final flow in [
      RecoverBullFlow.recoverVault,
      RecoverBullFlow.testVault,
      RecoverBullFlow.viewVaultKey,
      RecoverBullFlow.settings,
    ]) {
      testWidgets('hidden in ${flow.name}', (tester) async {
        _phone(tester);
        final presentation = _presentation(_cubit(passkeyAvailable: true));
        await tester.pumpWidget(
          _host(
            flow: flow,
            presentation: presentation,
            page: const PasswordInputPage(),
          ),
        );
        await tester.pump();

        expect(find.text('Use a passkey instead'), findsNothing);
        await _dispose(tester, presentation);
      });
    }

    testWidgets('offered below the password alternative on secure creation', (
      tester,
    ) async {
      _phone(tester);
      final presentation = _presentation(_cubit(passkeyAvailable: true));
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      final switchButton = find.text('Pick a password instead');
      final passkeyButton = find.text('Use a passkey instead');
      expect(switchButton, findsOneWidget);
      expect(passkeyButton, findsOneWidget);
      expect(
        tester.getTopLeft(passkeyButton).dy,
        greaterThan(tester.getBottomLeft(switchButton).dy),
      );
      expect(
        tester
            .widget<BullButton>(
              find.widgetWithText(BullButton, 'Use a passkey instead'),
            )
            .disabled,
        isFalse,
      );
      await _dispose(tester, presentation);
    });

    testWidgets('not offered while confirming the password', (tester) async {
      _phone(tester);
      final presentation = _presentation(_cubit(passkeyAvailable: true));
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Pick a password instead'));
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), 'vault-password');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Confirm'), findsOneWidget);
      expect(find.text('Use a passkey instead'), findsNothing);
      await _dispose(tester, presentation);
    });

    testWidgets('refuses passkey entry until the passphrase is acknowledged', (
      tester,
    ) async {
      _phone(tester);
      final presentation = _presentation(
        _cubit(passkeyAvailable: true),
        hasPassphrase: true,
      );
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      final passkey = find.widgetWithText(BullButton, 'Use a passkey instead');
      expect(tester.widget<BullButton>(passkey).disabled, isTrue);

      await tester.ensureVisible(find.text('Use a passkey instead'));
      await tester.tap(find.text('Use a passkey instead'));
      await tester.pumpAndSettle();
      expect(find.text('Create passkey backup'), findsNothing);

      await tester.tap(find.byType(BullCheckbox));
      await tester.pump();
      expect(tester.widget<BullButton>(passkey).disabled, isFalse);

      await tester.tap(find.text('Use a passkey instead'));
      await tester.pumpAndSettle();
      expect(find.text('Create passkey backup'), findsOneWidget);
      await _dispose(tester, presentation);
    });

    testWidgets('clears the typed secret before opening the passkey page', (
      tester,
    ) async {
      _phone(tester);
      final presentation = _presentation(_cubit(passkeyAvailable: true));
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Pick a password instead'));
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), 'staged-secret');

      await tester.ensureVisible(find.text('Use a passkey instead'));
      await tester.tap(find.text('Use a passkey instead'));
      await tester.pumpAndSettle();
      expect(find.text('Create passkey backup'), findsOneWidget);

      await tester.tap(find.text('Use a PIN instead'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextFormField>(find.byType(TextFormField));
      expect(field.controller?.text, isEmpty);
      await _dispose(tester, presentation);
    });
  });

  group('v2 creation page', () {
    testWidgets('matches the approved English copy without any input', (
      tester,
    ) async {
      _phone(tester);
      final presentation = _presentation(_cubit());
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const V2CreatePasskeyPage(),
        ),
      );
      await tester.pump();

      expect(find.text('Create passkey backup'), findsOneWidget);
      expect(find.text('Use a PIN instead'), findsOneWidget);
      expect(find.text('Passkey backup'), findsOneWidget);
      expect(
        find.text(
          'This backup will be unlocked with a passkey instead of a PIN.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'No PIN or password is created. Keep the exported vault key: '
          'it is the only other way to unlock this backup.',
        ),
        findsOneWidget,
      );
      expect(find.text('Secure your backup'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Vault Key'), findsNothing);
      await _dispose(tester, presentation);
    });

    testWidgets('matches the approved French copy', (tester) async {
      _phone(tester);
      final presentation = _presentation(_cubit());
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const V2CreatePasskeyPage(),
          locale: 'fr',
        ),
      );
      await tester.pump();

      expect(
        find.text('Créer une sauvegarde avec clé d’accès'),
        findsOneWidget,
      );
      expect(find.text('Utiliser un NIP à la place'), findsOneWidget);
      expect(find.text('Sauvegarde par clé d’accès'), findsOneWidget);
      expect(
        find.text(
          'Cette sauvegarde sera déverrouillée avec une clé d’accès au lieu '
          'd’un NIP.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Aucun NIP ni mot de passe n’est créé. Conservez la clé de '
          'coffre-fort exportée : c’est le seul autre moyen de déverrouiller '
          'cette sauvegarde.',
        ),
        findsOneWidget,
      );
      expect(find.byType(TextFormField), findsNothing);
      await _dispose(tester, presentation);
    });

    testWidgets('renders without layout exceptions in light and dark', (
      tester,
    ) async {
      _phone(tester);
      final presentation = _presentation(_cubit());
      for (final brightness in [Brightness.light, Brightness.dark]) {
        await tester.pumpWidget(
          _app(
            RecoverBullFlowHost(
              flow: RecoverBullFlow.secureVault,
              presentation: presentation,
              page: const V2CreatePasskeyPage(),
              copiedMessage: 'Copied',
              onTestVault: () {},
              onFinished: () {},
            ),
            brightness: brightness,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.text('Create passkey backup'), findsOneWidget);
        expect(find.text('Use a PIN instead'), findsOneWidget);
      }
      await _dispose(tester, presentation);
    });

    testWidgets('secondary returns to the untouched v1 form', (tester) async {
      _phone(tester);
      final presentation = _presentation(_cubit(passkeyAvailable: true));
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      await tester.ensureVisible(find.text('Use a passkey instead'));
      await tester.tap(find.text('Use a passkey instead'));
      await tester.pumpAndSettle();
      expect(find.text('Create passkey backup'), findsOneWidget);

      await tester.tap(find.text('Use a PIN instead'));
      await tester.pumpAndSettle();
      expect(find.text('Create passkey backup'), findsNothing);
      expect(find.text('PIN'), findsOneWidget);
      await _dispose(tester, presentation);
    });

    testWidgets('primary opens the provider choice without registering', (
      tester,
    ) async {
      _phone(tester);
      final fixture = _Fixture();
      final presentation = _presentation(
        _cubit(passkeyAvailable: true, fixture: fixture),
        hasPassphrase: true,
      );
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(BullCheckbox));
      await tester.pump();
      await tester.ensureVisible(find.text('Use a passkey instead'));
      await tester.tap(find.text('Use a passkey instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create passkey backup'));
      await tester.pumpAndSettle();

      expect(find.text('Select Vault Provider'), findsOneWidget);
      expect(fixture.port.registers, 0);
      expect(fixture.server.stores, 0);
      await _dispose(tester, presentation);
    });
  });

  group('provider selection in passkey mode', () {
    testWidgets('creates only once a provider is chosen, with the received '
        'acknowledgement', (tester) async {
      _phone(tester);
      final fixture = _Fixture();
      final presentation = _presentation(
        _cubit(passkeyAvailable: true, fixture: fixture),
        hasPassphrase: true,
      );
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(BullCheckbox));
      await tester.pump();
      await tester.ensureVisible(find.text('Use a passkey instead'));
      await tester.tap(find.text('Use a passkey instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create passkey backup'));
      await tester.pumpAndSettle();
      expect(fixture.port.registers, 0);

      await tester.tap(find.text('Custom location'));
      await tester.pumpAndSettle();

      expect(fixture.port.registers, 1);
      expect(fixture.server.stores, 1);
      expect(fixture.files.saves, 1);
      expect(presentation.cubit.state.completion?.vault.isPasskey, isTrue);
      expect(find.byType(VaultCreatedPage), findsOneWidget);
      expect(find.text('Encrypted Vault created!'), findsOneWidget);
      expect(find.text('Vault Key'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await _dispose(tester, presentation);
    });

    testWidgets('a provider failure retries the save without a new ceremony', (
      tester,
    ) async {
      _phone(tester);
      final fixture = _Fixture()..files.succeed = false;
      final presentation = _presentation(
        _cubit(passkeyAvailable: true, fixture: fixture),
        hasPassphrase: true,
      );
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.secureVault,
          presentation: presentation,
          page: const PasswordInputPage(),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(BullCheckbox));
      await tester.pump();
      await tester.ensureVisible(find.text('Use a passkey instead'));
      await tester.tap(find.text('Use a passkey instead'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create passkey backup'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom location'));
      await tester.pumpAndSettle();

      expect(fixture.port.registers, 1);
      expect(fixture.server.stores, 1);
      expect(find.text('Retry saving backup'), findsOneWidget);
      expect(
        find.text(
          'Your passkey backup is ready, but saving did not complete. '
          'Retry saving the same backup. No new passkey is created.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('password you already confirmed'),
        findsNothing,
      );
      expect(find.byType(VaultCreatedPage), findsNothing);

      fixture.files.succeed = true;
      await tester.tap(find.text('Retry saving backup'));
      await tester.pumpAndSettle();

      expect(fixture.port.registers, 1);
      expect(fixture.server.stores, 1);
      expect(fixture.files.saves, 2);
      expect(find.byType(VaultCreatedPage), findsOneWidget);
      expect(find.text('Vault Key'), findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await _dispose(tester, presentation);
    });
  });
}

PasskeyCeremonyUsecase _ceremony(_Port port) => PasskeyCeremonyUsecase(
  const PasskeyBackupPolicy(
    debug: true,
    android: true,
    network: BitcoinNetwork.regtest,
  ),
  port,
  random: Random(3),
);

final class _Fixture {
  _Fixture();
  final List<String> events = [];
  late final _Port port = _Port(events);
  late final _Vaults vaults = _Vaults(events);
  late final _Metadata metadata = _Metadata(events, _settings);
  late final _Monitoring monitoring = _Monitoring(events);
  late final _Server server = _Server(events);
  late final _Files files = _Files(events);

  late final CompleteVaultUsecase complete = CompleteVaultUsecase(
    TestVaultUsecase(vaults, _Wallets()),
    RestoreVaultUsecase(vaults, _Wallets()),
    metadata,
    monitoring,
  );

  late final ManageVaultSessionUsecase session = ManageVaultSessionUsecase(
    metadata,
    OpenKeyServerUsecase(metadata, _Sessions(server)),
    FetchVaultKeyUsecase(monitoring),
    CreateAndStoreVaultUsecase(
      CreateVaultUsecase(vaults, _Wallets()),
      SaveVaultUsecase(files, _Drive()),
      metadata,
      monitoring,
      FetchVaultKeyUsecase(monitoring),
      _ceremony(port),
      Random(11),
    ),
    complete,
  );
}

final class _Port implements PasskeyAuthenticatorPort {
  _Port(this.events);
  final List<String> events;
  int registers = 0;

  @override
  Future<Result<PasskeyRegistration, RecoverBullFailure>> register({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> prfSalt,
  }) async {
    events.add('register');
    registers++;
    return Ok(
      PasskeyRegistration(
        credentialId: List<int>.generate(16, (i) => 0x40 + i),
        prfOutput: List<int>.generate(32, (i) => 0xa0 + i),
      ),
    );
  }

  @override
  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> credentialId,
    required List<int> prfSalt,
  }) async => throw StateError('unexpected assertion');
}

final class _Vaults implements VaultRepository {
  _Vaults(this.events);
  final List<String> events;

  @override
  Future<Result<VaultBackup, RecoverBullFailure>> createPasskey(
    VaultContext context, {
    required List<int> backupId,
    required VaultPasskey passkey,
  }) async {
    events.add('seal');
    return Ok(
      VaultBackup(
        vault: EncryptedVault.passkey(
          id: convert.hex.encode(backupId),
          passkey: passkey,
          ciphertext: List<int>.filled(29, 0x5a),
          createdAt: DateTime.utc(2026, 11, 20),
        ),
        key: VaultKey('11' * 32),
        context: context,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Metadata implements BackupMetadataRepository {
  _Metadata(this.events, this.current);
  final List<String> events;
  final BackupSettings current;

  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async {
    events.add('settings');
    return Ok(current);
  }

  @override
  Future<Result<void, RecoverBullFailure>> markStored(
    VaultContext context,
    EncryptedVault vault,
  ) async {
    events.add('markStored');
    return const Ok(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Monitoring implements AttemptMonitoringRepository {
  _Monitoring(this.events);
  final List<String> events;

  @override
  Future<Result<void, RecoverBullFailure>> register(
    BackupSettings settings,
    EncryptedVault vault,
  ) async {
    events.add('monitor');
    return const Ok(null);
  }

  @override
  Future<Result<OwnBackupOperation, RecoverBullFailure>> begin(
    BackupSettings settings,
    EncryptedVault vault,
  ) async {
    events.add('begin');
    return Ok(OwnBackupOperation(1, settings));
  }

  @override
  Future<Result<void, RecoverBullFailure>> complete(
    OwnBackupOperation operation, {
    AttemptObservation? observation,
    bool lockout = false,
    bool trashed = false,
  }) async => const Ok(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Server implements KeyServerRepository {
  _Server(this.events);
  final List<String> events;
  int stores = 0;
  int trashes = 0;

  @override
  Future<Result<void, RecoverBullFailure>> storeWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
    VaultKey key,
  ) async {
    events.add('store');
    stores++;
    return const Ok(null);
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> trashWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  ) async {
    events.add('trash');
    trashes++;
    return Ok(VaultKeyFetch(VaultKey('22' * 32), null));
  }

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Files extends Fake implements FileSystem {
  _Files(this.events);
  final List<String> events;
  bool succeed = true;
  int saves = 0;

  @override
  Future<Result<bool, FileSystemFailure>> save({
    required String filename,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
  }) async {
    events.add('save');
    saves++;
    return Ok(succeed);
  }
}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Sessions implements KeyServerSessionRepository {
  _Sessions(this.server);
  final _Server server;

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async => Ok(this.server);
}

final class _Wallets implements RecoverBullWalletPort {
  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      Ok(_context);

  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async => Ok(requested);
}
