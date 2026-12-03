import 'package:drift/drift.dart';

@DataClassName('TransactionModel')
class Transactions extends Table {
  TextColumn get txid => text()();

  IntColumn get version => integer()();
  TextColumn get size => text()();
  TextColumn get vsize => text()();
  IntColumn get locktime => integer()();

  TextColumn get vin => text()();
  TextColumn get vout => text()();

  @override
  Set<Column> get primaryKey => {txid};
}
