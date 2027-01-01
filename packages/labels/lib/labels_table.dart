import 'package:drift/drift.dart';

// ! /!\ modifying these constants leads to a breaking change
const swapLabelSystem = 'swaps';
const autoSwapLabelSystem = 'auto-swap';
const payjoinLabelSystem = 'payjoin';
const selfSpendLabelSystem = 'self-spend';
const exchangeBuyLabelSystem = 'exchange_buy';
const exchangeSellLabelSystem = 'exchange_sell';
const arkExpiryPayoutLabelSystem = 'ark-expiry-payout';
const arkAutoswapLabelSystem = 'ark-autoswap';
const arkExitFeeLabelSystem = 'ark-exit-fee';
const arkExitLabelSystem = 'ark-exit';

enum LabelTypeColumn { tx, address, pubkey, input, output, xpub }

@DataClassName('LabelRow')
class LabelsTable extends Table {
  @override
  String get tableName => 'labels';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get label => text()();
  TextColumn get reference => text()();
  TextColumn get type => textEnum<LabelTypeColumn>()();
  TextColumn get origin => text().withDefault(const Constant(''))();

  /// `false` marks a user freeze (BIP329 `spendable: false`) on an output
  /// record, whatever its label text: a labelled output can be frozen, and it
  /// stays visible both as a label and as a freeze. `null` means the record
  /// says nothing about spendability.
  BoolColumn get spendable => boolean().nullable()();

  /// Type and attribution are part of the identity: the same text on an
  /// address and on an output are two records, and one outpoint keeps the
  /// attributions of several wallets, as BIP329 files and legacy imports do.
  /// An unattributed record stores the empty string (never NULL, which SQLite
  /// treats as distinct in unique keys); public and wire boundaries map it back
  /// to an absent origin.
  @override
  List<Set<Column>> get uniqueKeys => [
    {label, reference, type, origin},
  ];
}
