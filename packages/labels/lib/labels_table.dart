import 'package:drift/drift.dart';

// ! /!\ modifying these constants leads to a breaking change
const swapLabelSystem = 'swaps';
const autoSwapLabelSystem = 'auto-swap';
const payjoinLabelSystem = 'payjoin';
const selfSpendLabelSystem = 'self-spend';
const exchangeBuyLabelSystem = 'exchange_buy';
const exchangeSellLabelSystem = 'exchange_sell';

enum LabelTypeColumn { tx, address, pubkey, input, output, xpub }

@DataClassName('LabelRow')
class LabelsTable extends Table {
  @override
  String get tableName => 'labels';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get label => text()();
  TextColumn get reference => text()();
  TextColumn get type => textEnum<LabelTypeColumn>()();
  TextColumn get origin => text().nullable()();

  /// `false` marks a user freeze (BIP329 `spendable: false`) on an output
  /// record, whatever its label text: a labelled output can be frozen, and it
  /// stays visible both as a label and as a freeze. `null` means the record
  /// says nothing about spendability.
  BoolColumn get spendable => boolean().nullable()();

  /// Attribution is part of the identity so one outpoint can keep the
  /// attributions of several wallets, as BIP329 files and legacy imports do.
  /// Writers normalize a missing origin to the empty string so the constraint
  /// still deduplicates unattributed records (SQLite treats NULLs as distinct).
  @override
  List<Set<Column>> get uniqueKeys => [
    {label, reference, origin},
  ];
}
