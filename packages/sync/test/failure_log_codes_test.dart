import 'dart:io';

import 'package:bull_logger/bull_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sync/sync.dart';

void main() {
  test('every failure category survives persisted-log redaction', () async {
    final directory = Directory.systemTemp.createTempSync('failure-codes-');
    log = Logger.replace(directory: directory);
    addTearDown(() async {
      await log.flush();
      directory.deleteSync(recursive: true);
    });
    final failures = <SyncFailure>[
      SyncBusyFailure(),
      SyncNotFoundFailure(),
      SyncUnsupportedNetworkFailure(),
      SyncUnauthorizedNetworkFailure(),
      SyncInvalidCatalogFailure(),
      SyncStorageFailure(),
      SyncConnectionFailure(),
      SyncNeedsRepairFailure(),
      SyncRestartRequiredFailure(),
      SyncInitialScanRequiredFailure(),
      SyncInvalidAddressFailure(),
      SyncClosedFailure(),
      SyncInvalidTransactionFailure(),
      SyncNotFinalizableFailure(),
      SyncBroadcastRejectedFailure(),
      SyncAlreadyInChainFailure(),
      SyncOutcomeUnknownFailure(),
      SyncUnrecognizedReplyFailure(),
      SyncSpendBlockedFailure(),
      SyncProtectedInputsFailure(),
      SyncInsufficientFundsFailure(),
      SyncOutputBelowDustFailure(),
      SyncNoSpendableInputsFailure(),
      SyncFeeRateTooLowFailure(),
      SyncConsolidationRequiredFailure(),
      SyncOriginalSignaturesFailure(SignatureCheck.invalid),
      SyncSpendRefusedFailure(),
    ];
    for (final failure in failures) {
      log.warning('Wallet sync unavailable category=${failure.logCode}');
    }
    final lines = await log.readLogs();
    final categories = lines
        .where((line) => line.contains('category='))
        .map((line) => line.split('category=').last.split('\t').first)
        .toSet();
    expect(categories, {
      'busy',
      'not_found',
      'unsupported_network',
      'authorization',
      'invalid_catalog',
      'storage',
      'connection',
      'needs_repair',
      'restart_required',
      'initial_scan_required',
      'invalid_address',
      'closed',
      'invalid_transaction',
      'not_finalizable',
      'rejected',
      'already_in_chain',
      'outcome_unknown',
      'unrecognized_reply',
      'spend_blocked',
      'protected_inputs',
      'insufficient_funds',
      'output_below_dust',
      'no_spendable_inputs',
      'fee_rate_too_low',
      'consolidation_required',
      'original_signatures',
      'spend_refused',
    });
    expect(lines.join(), isNot(contains('[REDACTED]')));
  });
}
