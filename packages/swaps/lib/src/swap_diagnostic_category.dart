import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:swaps/src/domain/entities/swap.dart';
import 'package:swaps/src/domain/entities/swap_failure.dart';
import 'package:swaps/src/util.dart';

/// Labels for support logs, not a replacement for business failure mapping.
/// Never render the supplied error, its metadata, or its runtime type.
String swapDiagnosticCategory(Object error) => switch (error) {
  SwapsNetworkFailure() ||
  TimeoutException() ||
  SocketException() ||
  WebSocketException() ||
  HttpException() => 'network',
  SwapsStorageFailure() || SwapAmbiguousIdentityException() => 'storage',
  SwapsInvalidLockupFailure() => 'invalid_lockup',
  SwapsRefundNotFinalFailure() => 'timelock',
  SwapsLockupNotVisibleFailure(awaitingConfirmation: true) =>
    'lockup_not_confirmed',
  SwapsLockupNotVisibleFailure() => 'lockup_not_visible',
  SwapsServerLockupSpentFailure() => 'server_lockup_spent',
  SwapsAuthorizationFailure() => 'authorization',
  SwapsBusyFailure() => 'busy',
  SwapsMasterKeyUnavailableFailure() => 'master_key_unavailable',
  SwapsNotRestorableFailure() => 'not_restorable',
  SwapsBoltzUnavailableFailure() ||
  SwapCreationUnavailableException() => 'boltz_unavailable',
  SwapsBoltzCreationUnconfirmedFailure() ||
  SwapCreationUnconfirmedException() => 'creation_unconfirmed',
  SwapsInvoiceExpiryTooShortFailure() => 'invoice_expiry',
  SwapsBoltzRejectedFailure() => 'boltz_rejected',
  SwapsAmountOutOfLimitsFailure() ||
  SwapsAmountOutOfLimitsException() => 'amount_limits',
  SwapsUnexpectedFailure() => 'unexpected',
  BoltzApiException(isUnreachable: true) => 'network',
  BoltzApiException(statusCode: final int code)
      when code >= 400 && code < 500 =>
    'boltz_rejected',
  DioException(
    type: DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.connectionError,
  ) =>
    'network',
  DioException(response: Response<dynamic>(statusCode: final int code))
      when code >= 500 && code < 600 =>
    'network',
  StateError() => 'state',
  _ => 'unknown',
};

/// Why a node refused a broadcast, from the wording Electrum servers pass
/// on. A label only: the text itself is never logged.
String broadcastRefusalCategory(String message) {
  final text = message.toLowerCase();
  if (text.contains('min relay fee') ||
      text.contains('mempool min fee') ||
      text.contains('insufficient fee') ||
      text.contains('fee not met')) {
    return 'fee_too_low';
  }
  if (text.contains('missingorspent') ||
      text.contains('missing inputs') ||
      text.contains('missing-inputs')) {
    return 'inputs_missing_or_spent';
  }
  if (text.contains('txn-mempool-conflict')) return 'conflict';
  if (text.contains('non-final') ||
      text.contains('non-bip68-final') ||
      text.contains('locktime')) {
    return 'not_final';
  }
  if (text.contains('dust')) return 'dust';
  if (text.contains('script-verify') ||
      text.contains('signature') ||
      text.contains('witness')) {
    return 'script_invalid';
  }
  if (text.contains('in-ne-out') ||
      text.contains('value') ||
      text.contains('rangeproof') ||
      text.contains('surjection')) {
    return 'amounts_invalid';
  }
  return 'other';
}

/// Persisted status strings are not safe log values until matched to the enum.
String swapDiagnosticStatus(String storedStatus) {
  for (final status in SwapStatus.values) {
    if (status.name == storedStatus) return status.name;
  }
  return 'unknown';
}
