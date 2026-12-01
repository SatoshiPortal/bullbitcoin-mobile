import 'package:drift/drift.dart';

/// Frozen legacy permission projection; the legacy URL is never copied.
class RecoverbullPermissions extends Table {
  IntColumn get id => integer().autoIncrement()();
  BoolColumn get isPermissionGranted => boolean()();

  @override
  String get tableName => 'recoverbull';
}

/// Consent recorded for one effective key-server URL.
///
/// One row per server, shared by every network that resolves to it, so the
/// remaining legacy fallback can never leak a custom server's consent.
class RecoverbullPermissionOverrides extends Table {
  TextColumn get serverUrl => text()();
  BoolColumn get isPermissionGranted => boolean()();
  IntColumn get revision => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {serverUrl};
}
