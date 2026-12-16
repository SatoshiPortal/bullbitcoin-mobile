import 'package:bull_ui/pages.dart';

const activitySampleTxId =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const activitySampleAddress = 'bc1qdemorecipient80x09rz369jmr5l5';
const activityCopiedMessage = 'Copied to clipboard';

TransactionDetailsIdentifierRow activityIdentifier(
  String label,
  String value, {
  required bool transactionId,
}) => TransactionDetailsIdentifierRow(
  label: label,
  value: value,
  copyLabel: 'Copy',
  copiedMessage: activityCopiedMessage,
  transactionId: transactionId,
  shareLabel: 'Share',
);

TransactionDetailsFeeRow activityNetworkFee({required bool estimate}) =>
    TransactionDetailsFeeRow(
      label: 'Fees',
      title: 'Fee details',
      fees: const [(label: 'Network fee', value: '−482 sats')],
      total: (
        label: estimate ? 'Estimated total fees' : 'Total fees',
        value: '−482 sats',
      ),
      afterTotal: const [],
      explanation: 'Fee amounts shown are for this payment.',
    );
