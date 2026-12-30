import 'package:primitives/primitives.dart';
import 'package:exchange/src/domain/exchange_failure.dart';
import 'package:exchange/src/recipients/domain/entities/sepa_virtual_payee_status.dart';
import 'package:meta/meta.dart';

import '../../../domain/exchange_environment.dart';

/// The virtual payee lets a SEPA recipient receive Confidential SEPA payouts.
abstract interface class SepaVirtualPayeeRepository {
  @useResult
  Future<Result<SepaVirtualPayeeStatus, RecipientsFailure>> activate({
    required String recipientId,
    required ExchangeEnvironment environment,
  });

  /// Returns `null` when the user has no SEPA recipient with [recipientId].
  @useResult
  Future<Result<SepaVirtualPayeeStatus?, RecipientsFailure>> findStatus({
    required String recipientId,
    required ExchangeEnvironment environment,
  });
}
