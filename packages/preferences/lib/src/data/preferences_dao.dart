import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:drift/drift.dart';
import 'package:bull_tor/tor.dart';

import '../domain/settings_entity.dart';
import 'owner_settings_table.dart';
import 'owner_settings_table.drift.dart'
    show OwnerSettingsCompanion, OwnerSettingsRow;
import 'preferences_dao.drift.dart';
import 'recoverbull_permissions_table.dart';
import 'settings_model.dart';

@DriftAccessor(
  tables: [
    OwnerSettings,
    RecoverbullPermissions,
    RecoverbullPermissionOverrides,
  ],
)
class PreferencesDao extends DatabaseAccessor<GeneratedDatabase>
    with $PreferencesDaoMixin {
  static const _developerAuthorized =
      'is_superuser = 1 AND is_dev_mode_enabled = 1';
  static const _environmentAfterAuthorizationWrite =
      'CASE WHEN ? AND ($_developerAuthorized) THEN environment ELSE ? END';
  static final _knownEnvironments = Environment.values
      .map((environment) => "'${environment.name}'")
      .join(', ');

  PreferencesDao(super.attachedDatabase);

  Stream<OwnerSettingsRow?> watchSettings() => (select(
    ownerSettings,
  )..where((row) => row.id.equals(1))).watchSingleOrNull();

  /// Consent recorded for [serverUrl].
  ///
  /// Without an override, only the verified default URL may inherit the frozen
  /// historical projection: [inheritsHistoricalConsent] is computed by the
  /// composition owner that knows the canonical endpoint. Every other server
  /// starts without consent and can never inherit one.
  Future<({bool granted, int revision})?> readRecoverBullPermission({
    required String serverUrl,
    required bool inheritsHistoricalConsent,
  }) async {
    final current = await (select(
      recoverbullPermissionOverrides,
    )..where((row) => row.serverUrl.equals(serverUrl))).getSingleOrNull();
    if (current != null) {
      return (granted: current.isPermissionGranted, revision: current.revision);
    }
    // A server that is not the verified default starts without consent; it can
    // never inherit the frozen historical projection.
    if (!inheritsHistoricalConsent) return (granted: false, revision: 0);
    final legacy = await (select(
      recoverbullPermissions,
    )..where((row) => row.id.equals(1))).getSingleOrNull();
    if (legacy == null) return null;
    return (granted: legacy.isPermissionGranted, revision: 0);
  }

  /// Records consent for [serverUrl] only while [environment] is still the
  /// effective environment, using the same authorization rule as [fetch].
  Future<bool> setRecoverBullPermission(
    bool permission, {
    required String serverUrl,
    required Environment environment,
  }) async {
    final updated = await customUpdate(
      'INSERT INTO recoverbull_permission_overrides '
      '(server_url, is_permission_granted, revision) SELECT ?, ?, 1 '
      'WHERE EXISTS (SELECT 1 FROM settings WHERE id = 1 '
      'AND (NOT ($_developerAuthorized) OR environment IN ($_knownEnvironments)) '
      'AND CASE WHEN ($_developerAuthorized) THEN environment ELSE ? END = ?) '
      'ON CONFLICT (server_url) DO UPDATE SET '
      'is_permission_granted = excluded.is_permission_granted, '
      'revision = recoverbull_permission_overrides.revision + 1',
      variables: [
        Variable(serverUrl),
        Variable(permission ? 1 : 0),
        Variable(Environment.mainnet.name),
        Variable(environment.name),
      ],
      updates: {recoverbullPermissionOverrides},
    );
    return updated == 1;
  }

  Future<OwnerSettingsRow> _readSettingsRow() async {
    final row = await (select(
      ownerSettings,
    )..where((row) => row.id.equals(1))).getSingleOrNull();
    if (row == null) throw const PreferencesMissingRowException();
    return row;
  }

  /// Projects the effective network without changing the stored settings.
  Future<SettingsModel> fetch() async {
    final row = await _readSettingsRow();
    if (!BitcoinUnit.values.any((value) => value.name == row.bitcoinUnit)) {
      throw const FormatException('Invalid stored preferences');
    }
    if (row.environment != Environment.mainnet.name &&
        (!row.isSuperuser || !row.isDevModeEnabled)) {
      return SettingsModel.fromSqlite(
        row.copyWith(
          environment: Environment.mainnet.name,
          isDevModeEnabled: false,
        ),
      );
    }
    if (!Environment.values.any((value) => value.name == row.environment)) {
      throw const FormatException('Invalid stored preferences');
    }
    return SettingsModel.fromSqlite(row);
  }

  Future<void> _requireUpdated(Future<int> pending) async {
    if (await pending != 1) throw const PreferencesMissingRowException();
  }

  Future<void> setEnvironment(Environment env) {
    Future<void> write() => _requireUpdated(
      (update(ownerSettings)..where((row) => row.id.equals(1))).write(
        OwnerSettingsCompanion(environment: Value(env.name)),
      ),
    );
    if (env.isMainnet) return write();

    // A caller's earlier authorization check can race with revocation.
    return transaction(() async {
      final row = await _readSettingsRow();
      if (!row.isSuperuser || !row.isDevModeEnabled) {
        throw const PreferencesEnvironmentUnauthorizedException();
      }
      await write();
    });
  }

  Future<void> setStartAmountsInFiat(bool fiat) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(id: const Value(1), startAmountsInFiat: Value(fiat)),
          ),
    );
  }

  Future<void> setBitcoinUnit(BitcoinUnit bitcoinUnit) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(id: const Value(1), bitcoinUnit: Value(bitcoinUnit.name)),
          ),
    );
  }

  Future<void> setLanguage(Language language) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update((f) => f(id: const Value(1), language: Value(language.name))),
    );
  }

  Future<void> setCurrency(String currencyCode) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update((f) => f(id: const Value(1), currency: Value(currencyCode))),
    );
  }

  Future<void> setHideAmounts(bool hide) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update((f) => f(id: const Value(1), hideAmounts: Value(hide))),
    );
  }

  Future<void> setIsSuperuser(bool isSuperuser) async {
    final mainnet = Environment.mainnet.name;
    await _requireUpdated(
      customUpdate(
        'UPDATE settings SET is_superuser = ?, '
        'is_dev_mode_enabled = CASE WHEN environment != ? '
        'AND NOT (? AND ($_developerAuthorized)) '
        'THEN 0 ELSE is_dev_mode_enabled END, '
        'environment = $_environmentAfterAuthorizationWrite WHERE id = 1',
        variables: [
          Variable(isSuperuser),
          Variable(mainnet),
          Variable(isSuperuser),
          Variable(isSuperuser),
          Variable(mainnet),
        ],
        updates: {ownerSettings},
        updateKind: UpdateKind.update,
      ),
    );
  }

  Future<void> setIsDevMode(bool isEnabled) async {
    // Granting a flag must not activate a previously blocked saved network.
    // The expression uses the authorization from before this UPDATE.
    await _requireUpdated(
      customUpdate(
        'UPDATE settings SET is_dev_mode_enabled = ?, '
        'environment = $_environmentAfterAuthorizationWrite WHERE id = 1',
        variables: [
          Variable(isEnabled),
          Variable(isEnabled),
          Variable(Environment.mainnet.name),
        ],
        updates: {ownerSettings},
        updateKind: UpdateKind.update,
      ),
    );
  }

  Future<void> setTorProxy({required bool enabled, required int port}) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(
              id: const Value(1),
              useTorProxy: Value(enabled),
              torProxyPort: Value(port),
            ),
          ),
    );
  }

  Future<void> setTorTransportMode(TorTransportMode mode) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(id: const Value(1), torTransportMode: Value(mode.name)),
          ),
    );
  }

  Future<void> setLastSuccessfulTorTransport(TorTransport transport) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(
              id: const Value(1),
              lastSuccessfulTorTransport: Value(transport.name),
            ),
          ),
    );
  }

  Future<void> setThemeMode(AppThemeMode themeMode) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(id: const Value(1), themeMode: Value(themeMode.name)),
          ),
    );
  }

  Future<void> setErrorReportingEnabled(bool enabled) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) =>
                f(id: const Value(1), isErrorReportingEnabled: Value(enabled)),
          ),
    );
  }

  Future<void> setScreenCaptureProtectionEnabled(bool enabled) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(
              id: const Value(1),
              screenCaptureProtectionEnabled: Value(enabled),
            ),
          ),
    );
  }

  Future<void> setShowPaymentAnimations(bool enabled) async {
    await _requireUpdated(
      managers.ownerSettings
          .filter((row) => row.id(1))
          .update(
            (f) => f(id: const Value(1), showPaymentAnimations: Value(enabled)),
          ),
    );
  }
}

final class PreferencesMissingRowException implements Exception {
  const PreferencesMissingRowException();
}

final class PreferencesEnvironmentUnauthorizedException implements Exception {
  const PreferencesEnvironmentUnauthorizedException();
}
