import 'package:atlas/frames/atlas_identifier_actions.dart';
import 'package:bull_ui/bull_ui.dart' show BullAmountSign;
import 'package:transactions_pages/transactions_pages.dart';
import 'package:material_ui/material_ui.dart' show BuildContext;

const activitySampleTxId =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

/// A synthetic recipient: its data part uses characters Bech32 never allows,
/// so no checksum can validate it.
const activitySampleAddress = 'bc1qdemorecipient80x09rz369jmr5l5';
const activitySamplePayjoinUri = 'bitcoin:$activitySampleAddress?amount=0.0025';
const activitySampleOrderNumber = '10482';
const activitySampleNote = 'Coffee with Alex';

/// What a fixed variant of a details screen stands for: the screen shown, the
/// unit and the note are independent of each other, as in the app.
typedef ActivityDetailsState = ({bool status, bool otherUnit, bool note});

ActivityDetailsState activityDetailsState(String variant) => (
  status: variant.startsWith('status'),
  otherUnit: variant.contains('-btc'),
  note: variant.endsWith('-note'),
);

String activityDetailsVariant(ActivityDetailsState state) => [
  state.status ? 'status' : 'details',
  if (state.otherUnit) 'btc',
  if (state.note) 'note',
].join('-');

final activitySampleTime = DateTime(2026, 12, 16, 9, 41);

TransactionDetailsIdentifierRow activityIdentifier(
  BuildContext context,
  TransactionDetailsLabel label,
  String value, {
  required bool transactionId,
  required bool hasExplorer,
}) => TransactionDetailsIdentifierRow(
  label: label,
  value: value,
  transactionId: transactionId,
  onShare: atlasIdentifierShare(context, value),
  onExplorer: hasExplorer ? atlasIdentifierExplorer : null,
);

TransactionDetailsFeeRow activityNetworkFee({
  required bool estimate,
}) => TransactionDetailsFeeRow(
  fees: const [
    (
      label: TransactionDetailsLabel.kind(.networkFee),
      amount: TransactionDetailsAmount.sats(482, sign: BullAmountSign.debit),
    ),
  ],
  estimate: estimate,
  total: const TransactionDetailsAmount.sats(482, sign: BullAmountSign.debit),
  afterTotal: const [],
  explanation: TransactionDetailsFeeExplanation.payment,
);
