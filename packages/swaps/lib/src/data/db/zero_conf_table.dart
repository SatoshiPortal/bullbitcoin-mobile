import 'package:drift/drift.dart';

/// One row per environment (`NetworkEnv.name`); an environment without a
/// row uses the defaults below.
@DataClassName('ZeroConfRow')
class ZeroConfSettings extends Table {
  TextColumn get environment => text()();
  BoolColumn get bitcoin => boolean().withDefault(const Constant(false))();
  BoolColumn get liquid => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {environment};
}
