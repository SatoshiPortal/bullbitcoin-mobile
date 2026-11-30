import 'dart:math';

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';
import 'package:bull_recoverbull/src/domain/entities/attempt_observation.dart';
import 'package:bull_recoverbull/src/domain/entities/backup_monitoring.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_backup_policy.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_ceremony.dart';
import 'package:bull_recoverbull/src/domain/entities/passkey_server_keys.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_key_fetch.dart';
import 'package:bull_recoverbull/src/domain/entities/vault_provider.dart';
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
import 'package:bull_recoverbull/src/ui/pages/connecting_page.dart';
import 'package:bull_recoverbull/src/ui/pages/fetch_vault_key_page.dart';
import 'package:bull_recoverbull/src/ui/pages/password_input_page.dart';
import 'package:bull_recoverbull/src/ui/pages/vault_completed_pages.dart';
import 'package:bull_recoverbull/src/ui/pages/vault_provider_selection_page.dart';
import 'package:bull_recoverbull/src/ui/pages/vault_selected_page.dart';
import 'package:bull_recoverbull/src/ui/recoverbull_flow_navigator.dart';
import 'package:bull_recoverbull/src/ui/screens/view_vault_key_page.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:file_system/file_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_privacy/screen_privacy.dart';

const _channel = MethodChannel('com.flutterplaza.no_screenshot_methods');

final _context = VaultContext(
  fingerprint: Fingerprint('73c5da0a'),
  network: BitcoinNetwork.regtest,
);

final _settings = BackupSettings(
  server: Uri.parse('http://fixture.onion'),
  permissionGranted: true,
  monitoringEnabled: true,
  generation: 1,
);

final _backupId = List<int>.generate(32, (i) => i + 1);
final _credentialId = List<int>.generate(16, (i) => 0x40 + i);

final _passkeyVault = EncryptedVault.passkey(
  id: _hex(_backupId),
  passkey: VaultPasskey(
    rpId: PasskeyBackupPolicy.relyingPartyId,
    credentialId: _credentialId,
  ),
  ciphertext: List<int>.filled(64, 0x5a),
  createdAt: DateTime.utc(2026, 11, 20, 12, 30),
);

final _passwordVault = EncryptedVault(
  id: _hex(_backupId),
  salt: '22' * 16,
  ciphertext: List<int>.filled(64, 0x5a),
  createdAt: DateTime.utc(2026, 11, 20, 12, 30),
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

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Future<void> _drain(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pump(const Duration(milliseconds: 400));
}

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

  testWidgets('version 1 selected vault keeps the password screen', (
    tester,
  ) async {
    _phone(tester);
    final harness = _Harness(vault: _passwordVault);
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _host(
        flow: RecoverBullFlow.recoverVault,
        presentation: presentation,
        page: const VaultSelectedPage(provider: VaultProvider.customLocation),
      ),
    );
    await tester.pump();

    expect(find.text('Decrypt vault'), findsOneWidget);
    expect(find.text('Unlock with passkey'), findsNothing);
    expect(find.text('Passkey backup'), findsNothing);

    await tester.tap(find.text('Decrypt vault'));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputPage), findsOneWidget);
    expect(harness.port.asserts, 0);
    expect(harness.events.network, isEmpty);
    await _dispose(tester, presentation);
  });

  testWidgets('version 2 selected vault shows the approved composition', (
    tester,
  ) async {
    _phone(tester);
    final harness = _Harness(vault: _passkeyVault);
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _host(
        flow: RecoverBullFlow.recoverVault,
        presentation: presentation,
        page: const VaultSelectedPage(provider: VaultProvider.googleDrive),
      ),
    );
    await tester.pump();

    expect(find.text('Unlock with passkey'), findsOneWidget);
    expect(find.text('Enter a vault key instead'), findsOneWidget);
    expect(find.text('Passkey backup'), findsOneWidget);
    expect(find.text('Decrypt vault'), findsNothing);
    expect(find.text('See more vaults'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(BullSecretTextInput), findsNothing);
    expect(harness.port.asserts, 0);
    expect(harness.events.network, isEmpty);
    await _dispose(tester, presentation);
  });

  testWidgets('version 2 labels are translated', (tester) async {
    _phone(tester);
    final harness = _Harness(vault: _passkeyVault);
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _host(
        flow: RecoverBullFlow.testVault,
        presentation: presentation,
        page: const VaultSelectedPage(provider: VaultProvider.customLocation),
        locale: 'fr',
      ),
    );
    await tester.pump();

    expect(find.text('Déverrouiller avec une clé d’accès'), findsOneWidget);
    expect(find.text('Entrer une clé de coffre-fort'), findsOneWidget);
    expect(find.text('Sauvegarde par clé d’accès'), findsOneWidget);
    await _dispose(tester, presentation);
  });

  testWidgets(
    'unlocking asserts once, then opens the server and completes the test',
    (tester) async {
      _phone(tester);
      final harness = _Harness(vault: _passkeyVault);
      final presentation = harness.presentation();
      await tester.pumpWidget(
        _host(
          flow: RecoverBullFlow.testVault,
          presentation: presentation,
          page: const VaultSelectedPage(provider: VaultProvider.customLocation),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Unlock with passkey'));
      await _drain(tester);

      final events = harness.events.list;
      expect(harness.port.asserts, 1);
      expect(events.first, 'assert');
      expect(events.indexOf('assert'), lessThan(events.indexOf('settings')));
      expect(events.indexOf('assert'), lessThan(events.indexOf('open')));
      expect(events.indexOf('open'), lessThan(events.indexOf('fetchWithKeys')));
      expect(harness.server.fetches, 1);
      expect(harness.vaults.fingerprints, 1);
      expect(harness.cubit.state.completion, isNotNull);
      expect(find.byType(FetchVaultKeyPage), findsNothing);
      expect(find.byType(VaultVerifiedPage), findsOneWidget);
      await _dispose(tester, presentation);
    },
  );

  testWidgets('an unavailable passkey fails without any server route', (
    tester,
  ) async {
    _phone(tester);
    final harness = _Harness(vault: _passkeyVault);
    harness.port.answer = const Err(VaultPasskeyUnavailableFailure());
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _host(
        flow: RecoverBullFlow.testVault,
        presentation: presentation,
        page: const VaultSelectedPage(provider: VaultProvider.customLocation),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Unlock with passkey'));
    await _drain(tester);

    expect(harness.port.asserts, 1);
    expect(harness.events.network, isEmpty);
    expect(find.byType(VaultSelectedPage), findsOneWidget);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 4));
    await _dispose(tester, presentation);
  });

  testWidgets('the secondary action opens the vault-key input offline', (
    tester,
  ) async {
    _phone(tester);
    final harness = _Harness(vault: _passkeyVault);
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _host(
        flow: RecoverBullFlow.testVault,
        presentation: presentation,
        page: const VaultSelectedPage(provider: VaultProvider.customLocation),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Enter a vault key instead'));
    await tester.pumpAndSettle();

    expect(find.byType(PasswordInputPage), findsOneWidget);
    expect(harness.port.asserts, 0);
    expect(harness.events.network, isEmpty);
    await _dispose(tester, presentation);
  });

  testWidgets('viewing the key asserts again on every invocation', (
    tester,
  ) async {
    _phone(tester);
    final harness = _Harness(vault: _passkeyVault);
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _host(
        flow: RecoverBullFlow.viewVaultKey,
        presentation: presentation,
        page: const VaultSelectedPage(provider: VaultProvider.customLocation),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Unlock with passkey'));
    await _drain(tester);
    expect(find.byType(ViewVaultKeyPage), findsOneWidget);
    expect(harness.port.asserts, 1);

    await Navigator.of(tester.element(find.byType(ViewVaultKeyPage)))
        .maybePop();
    await _drain(tester);
    expect(find.byType(VaultSelectedPage), findsOneWidget);

    await tester.tap(find.text('Unlock with passkey'));
    await _drain(tester);
    expect(find.byType(ViewVaultKeyPage), findsOneWidget);
    expect(harness.port.asserts, 2);
    expect(harness.server.fetches, 2);
    await _dispose(tester, presentation);
  });

  testWidgets('non-secure flows select a vault before any server route', (
    tester,
  ) async {
    _phone(tester);
    final harness = _Harness();
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _app(
        RecoverBullFlowNavigator(
          flow: RecoverBullFlow.recoverVault,
          presentation: () async => presentation,
          copiedMessage: 'Copied',
          onTestVault: () {},
          onFinished: () {},
        ),
      ),
    );
    await _drain(tester);

    expect(find.byType(VaultProviderSelectionPage), findsOneWidget);
    expect(find.byType(ConnectingPage), findsNothing);
    expect(harness.events.network, isEmpty);
    expect(harness.events.list, ['settings']);
    await _dispose(tester, presentation);
  });

  testWidgets('secure flows still start from the connection check', (
    tester,
  ) async {
    _phone(tester);
    final harness = _Harness();
    final presentation = harness.presentation();
    await tester.pumpWidget(
      _app(
        RecoverBullFlowNavigator(
          flow: RecoverBullFlow.secureVault,
          presentation: () async => presentation,
          copiedMessage: 'Copied',
          onTestVault: () {},
          onFinished: () {},
        ),
      ),
    );
    await _drain(tester);

    expect(
      harness.events.list.where((event) => event == 'probe'),
      hasLength(1),
    );
    expect(harness.events.list.where((event) => event == 'open'), hasLength(1));
    await _dispose(tester, presentation);
  });
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class _Events {
  final List<String> list = [];

  static const _network = {
    'open',
    'probe',
    'begin',
    'fetch',
    'fetchWithKeys',
    'trash',
    'trashWithKeys',
    'store',
    'storeWithKeys',
  };

  List<String> get network =>
      list.where((event) => _network.contains(event)).toList();

  void add(String event) => list.add(event);
}

final class _Harness {
  _Harness({EncryptedVault? vault})
    : events = _Events(),
      port = _Port(_Events()) {
    // One list shared by every fake, so ordering is observable.
    port.events = events;
    vaults = _Vaults(events);
    metadata = _Metadata(events);
    monitoring = _Monitoring(events);
    server = _Server(events);
    final fetch = FetchVaultKeyUsecase(monitoring);
    final ceremony = PasskeyCeremonyUsecase(
      const PasskeyBackupPolicy(
        debug: true,
        android: true,
        network: BitcoinNetwork.regtest,
      ),
      port,
      random: Random(3),
    );
    final session = ManageVaultSessionUsecase(
      metadata,
      OpenKeyServerUsecase(metadata, _Sessions(server, events)),
      fetch,
      CreateAndStoreVaultUsecase(
        CreateVaultUsecase(vaults, _Wallets(_context)),
        SaveVaultUsecase(_Files(), _Drive()),
        metadata,
        monitoring,
        fetch,
        ceremony,
        Random(11),
      ),
      CompleteVaultUsecase(
        TestVaultUsecase(vaults, _Wallets(_context)),
        RestoreVaultUsecase(vaults, _Wallets(_context)),
        metadata,
        monitoring,
      ),
      ceremony,
    );
    cubit = VaultFlowCubit(
      ManageBackupSettingsUsecase(metadata, const VaultStorageFailure()),
      (
        pick: PickVaultUsecase(_Files()),
        list: ListDriveVaultsUsecase(_Drive()),
        select: ReadDriveVaultUsecase(_Drive()),
        delete: DeleteDriveVaultUsecase(_Drive()),
        export: ExportDriveVaultUsecase(_Files(), _Drive()),
      ),
      session,
      CompleteVaultUsecase(
        TestVaultUsecase(vaults, _Wallets(_context)),
        RestoreVaultUsecase(vaults, _Wallets(_context)),
        metadata,
        monitoring,
      ),
      unavailable: const VaultStorageFailure(),
      vault: vault,
      passkeyAvailable: true,
    );
  }

  final _Events events;
  late final _Vaults vaults;
  late final _Metadata metadata;
  late final _Monitoring monitoring;
  late final _Server server;
  late final VaultFlowCubit cubit;
  final _Port port;

  VaultFlowPresentation presentation() =>
      VaultFlowPresentation(cubit, const Ok(BitcoinNetwork.regtest), null);
}

final class _Port implements PasskeyAuthenticatorPort {
  _Port(this.events);

  _Events events;
  int asserts = 0;
  Result<PasskeyAssertion, RecoverBullFailure>? answer;

  @override
  Future<Result<PasskeyAssertion, RecoverBullFailure>> assertPasskey({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> credentialId,
    required List<int> prfSalt,
  }) async {
    events.add('assert');
    asserts++;
    return answer ??
        Ok(
          PasskeyAssertion(
            credentialId: List<int>.of(credentialId),
            userHandle: List<int>.of(backupId),
            prfOutput: List<int>.generate(32, (i) => 0xa0 + i),
          ),
        );
  }

  @override
  Future<Result<PasskeyRegistration, RecoverBullFailure>> register({
    required String rpId,
    required List<int> challenge,
    required List<int> backupId,
    required List<int> prfSalt,
  }) => throw StateError('registration is not expected here');
}

final class _Vaults extends Fake implements VaultRepository {
  _Vaults(this.events);

  final _Events events;
  int fingerprints = 0;
  int restores = 0;

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> fingerprint(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
  }) async {
    events.add('fingerprint');
    fingerprints++;
    return Ok(Fingerprint('73c5da0a'));
  }

  @override
  Future<Result<Fingerprint, RecoverBullFailure>> restore(
    EncryptedVault vault,
    VaultKey key, {
    String passphrase = '',
    bool allowUnverified = false,
  }) async {
    events.add('restore');
    restores++;
    return Ok(Fingerprint('73c5da0a'));
  }
}

final class _Metadata extends Fake implements BackupMetadataRepository {
  _Metadata(this.events);

  final _Events events;

  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async {
    events.add('settings');
    return Ok(_settings);
  }

  @override
  Future<Result<void, RecoverBullFailure>> markVerified(
    VaultContext context,
    EncryptedVault vault,
  ) async => const Ok(null);
}

final class _Monitoring extends Fake implements AttemptMonitoringRepository {
  _Monitoring(this.events);

  final _Events events;

  @override
  Future<Result<void, RecoverBullFailure>> register(
    BackupSettings settings,
    EncryptedVault vault,
  ) async => const Ok(null);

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
  }) async {
    events.add('complete');
    return const Ok(null);
  }
}

final class _Server extends Fake implements KeyServerRepository {
  _Server(this.events);

  final _Events events;
  Result<VaultKeyFetch, RecoverBullFailure> answer = Ok(
    VaultKeyFetch(VaultKey('11' * 32), null),
  );
  int fetches = 0;

  @override
  Duration get operationTimeout => const Duration(seconds: 1);

  @override
  Future<Result<void, RecoverBullFailure>> probe() async {
    events.add('probe');
    return const Ok(null);
  }

  @override
  Future<Result<VaultKeyFetch, RecoverBullFailure>> fetchWithKeys(
    EncryptedVault vault,
    PasskeyServerKeys keys,
  ) async {
    events.add('fetchWithKeys');
    fetches++;
    return answer;
  }

  @override
  Future<void> close() async {}
}

final class _Sessions extends Fake implements KeyServerSessionRepository {
  _Sessions(this.server, this.events);

  final _Server server;
  final _Events events;

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) async {
    events.add('open');
    return Ok(this.server);
  }
}

final class _Files extends Fake implements FileSystem {}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Wallets extends Fake implements RecoverBullWalletPort {
  _Wallets(this.context);

  final VaultContext context;

  @override
  Future<Result<VaultContext?, RecoverBullFailure>> currentDefault() async =>
      Ok(context);

  @override
  Future<Result<VaultContext, RecoverBullFailure>> restoreDefaults(
    VaultContext requested,
  ) async => Ok(requested);
}
