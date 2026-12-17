import 'package:backup_metadata/backup_metadata.dart' show BackupMetadata;
import 'package:material_ui/material_ui.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/storage.dart' show SecretsInventory;
import 'package:preferences/preferences.dart';

import 'package:bull_tor/tor.dart';
import 'package:go_router/go_router.dart';

import '../../generated/l10n/recoverbull_localizations.dart';
import '../domain/entities/encrypted_vault.dart' as domain;
import '../domain/entities/recoverbull_flow.dart';
import '../domain/recoverbull_environment_port.dart';
import '../domain/recoverbull_permission_port.dart';
import '../domain/recoverbull_route_port.dart';
import '../recoverbull_flow_navigator.dart';
import '../widgets/backup_alarm_overlay.dart';
import '../widgets/recoverbull_widgets.dart' show ViewVaultKeyWarningSheet;
import 'recoverbull_runtime.dart';

import '../data/secrets_vault_repository.dart';
import '../domain/recoverbull_wallet_port.dart';
import '../domain/usecases/create_vault_usecase.dart';
import '../domain/usecases/restore_vault_usecase.dart';
import '../domain/usecases/test_vault_usecase.dart';
import '../domain/usecases/backup_warning_needed_usecase.dart';
import '../data/database/recoverbull_wallet_backups.dart';
import 'recoverbull_facade.dart';

/// Composition stays separate from the feature's business interface.
final class RecoverBullFeature {
  final RecoverBullFacade facade;
  final RecoverBullRuntime? _runtime;

  const RecoverBullFeature._(this.facade, [this._runtime]);

  static const localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    RecoverBullLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  static Future<RecoverBullFeature> mount({
    required Secrets secrets,
    required RecoverBullWalletPort wallets,
    required RecoverBullEnvironmentPort environment,
    required RecoverBullPermissionPort permission,
    required RecoverBullRoutePort routes,
    required TorHttpClientFactory clients,
    required SecretsInventory inventory,
    required ActiveEnvironmentReader activeEnvironment,
    required RecoverBullWalletBackups backups,
    BackupMetadata? dataBackup,
    bool Function() dataBackupAvailable = _always,
    Future<void> Function() dataBackupReady = _ready,
  }) async {
    final runtime = await RecoverBullRuntime.open(
      secrets: secrets,
      wallets: wallets,
      environment: environment,
      permission: permission,
      routes: routes,
      clients: clients,
      backups: backups,
      inventory: inventory,
      dataBackup: dataBackup,
      dataBackupAvailable: dataBackupAvailable,
      dataBackupReady: dataBackupReady,
    );
    final vaults = SecretsVaultRepository(secrets, inventory);
    return RecoverBullFeature._(
      RecoverBullFacade(
        CreateVaultUsecase(vaults, wallets),
        TestVaultUsecase(vaults, wallets),
        RestoreVaultUsecase(vaults, wallets),
        runtime.readStatus,
        runtime.coldStart,
        runtime.checkServer,
        runtime.parseVault,
        runtime.settings,
        runtime.recoverServerVault,
        runtime.backupProjection,
        BackupWarningNeededUsecase(
          inventory: inventory,
          environment: activeEnvironment,
          readBackup: backups.read,
          status: runtime.readStatus.execute,
        ).execute,
      ),
      runtime,
    );
  }

  GoRoute route({
    required String Function(BuildContext) copiedMessage,
    required void Function(BuildContext) onRecovered,
    required void Function(BuildContext) onTested,
    void Function(BuildContext)? onOpenTorSettings,
    void Function(BuildContext)? onOpenDataBackup,
    Future<bool?> Function(BuildContext)? onOpenDataRestore,
  }) => GoRoute(
    path: '/recoverbull-flows',
    name: 'recoverbullFlows',
    builder: (context, state) {
      final runtime = _runtime;
      if (runtime == null) throw StateError('RecoverBull has not been mounted');
      final request = state.extra;
      final flow = request is RecoverBullFlowRequest
          ? request.flow
          : RecoverBullFlow.settings;
      return RecoverBullFlowNavigator(
        flow: flow,
        presentation: () => runtime.flow(
          flow,
          vault: request is RecoverBullFlowRequest ? request.vault : null,
        ),
        copiedMessage: copiedMessage(context),
        onRecovered: () => onRecovered(context),
        onFinished: () => onTested(context),
        onOpenTorSettings: onOpenTorSettings == null
            ? null
            : () => onOpenTorSettings(context),
        onOpenDataBackup: onOpenDataBackup == null
            ? null
            : () => onOpenDataBackup(context),
        onOpenDataRestore: onOpenDataRestore == null
            ? null
            : () => onOpenDataRestore(context),
        onTestVault: () => context.pushReplacementNamed(
          'recoverbullFlows',
          extra: const RecoverBullFlowRequest(RecoverBullFlow.testVault),
        ),
      );
    },
  );

  /// Opens [flow]; revealing the vault key first asks the user to acknowledge
  /// where not to keep it.
  static Future<T?> open<T>(
    BuildContext context,
    RecoverBullFlow flow, {
    domain.EncryptedVault? vault,
  }) async {
    if (flow == RecoverBullFlow.viewVaultKey) {
      final confirmed = await ViewVaultKeyWarningSheet.show(context);
      if (confirmed != true || !context.mounted) return null;
    }
    return context.pushNamed<T>(
      'recoverbullFlows',
      extra: RecoverBullFlowRequest(flow, vault),
    );
  }

  Future<void> dispose() async => _runtime?.dispose();

  Widget withAlerts(Widget child, {required VoidCallback onOpen}) =>
      BackupAlarmOverlay(
        child: child,
        create: () => _runtime?.monitoringPresenter(),
        onOpen: (_) => onOpen(),
      );

  factory RecoverBullFeature.create({
    required Secrets secrets,
    required RecoverBullWalletPort wallets,
    required SecretsInventory inventory,
  }) {
    final vaults = SecretsVaultRepository(secrets, inventory);
    return RecoverBullFeature._(
      RecoverBullFacade(
        CreateVaultUsecase(vaults, wallets),
        TestVaultUsecase(vaults, wallets),
        RestoreVaultUsecase(vaults, wallets),
      ),
    );
  }
}

final class RecoverBullFlowRequest {
  final RecoverBullFlow flow;
  final domain.EncryptedVault? vault;
  const RecoverBullFlowRequest(this.flow, [this.vault]);
}

bool _always() => true;

Future<void> _ready() async {}
