import 'package:atlas/frames/atlas_identifier_actions.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionDetailsFeeRow, TransactionDetailsIdentifierRow;
import 'package:material_ui/material_ui.dart' show BuildContext;

const activitySampleTxId =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const activitySampleAddress = 'bc1qdemorecipient80x09rz369jmr5l5';
const activityCopiedMessage = 'Copied to clipboard';

TransactionDetailsIdentifierRow activityIdentifier(
  BuildContext context,
  String label,
  String value, {
  required bool transactionId,
  required bool hasExplorer,
}) => TransactionDetailsIdentifierRow(
  label: label,
  value: value,
  copyLabel: 'Copy',
  copiedMessage: activityCopiedMessage,
  transactionId: transactionId,
  shareLabel: 'Share',
  onShare: atlasIdentifierShare(context, value),
  explorerLabel: hasExplorer ? 'View in explorer' : null,
  onExplorer: hasExplorer ? atlasIdentifierExplorer : null,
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
