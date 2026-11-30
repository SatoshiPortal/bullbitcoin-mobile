import 'package:drift/drift.dart';

@DataClassName('MempoolServerRow')
class MempoolServers extends Table {
  TextColumn get url => text()();

  /// The chain-qualified persistence code from `package:primitives` — never a
  /// bare `Network.name`, which is not unique across chains.
  TextColumn get network => text()();

  BoolColumn get isCustom => boolean()();
  BoolColumn get enableSsl => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {url, network};
}
