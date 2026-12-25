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
  SwapsClaimAwaitsUserFailure() => 'awaits_user',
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

/// Persisted status strings are not safe log values until matched to the enum.
String swapDiagnosticStatus(String storedStatus) {
  for (final status in SwapStatus.values) {
    if (status.name == storedStatus) return status.name;
  }
  return 'unknown';
}
