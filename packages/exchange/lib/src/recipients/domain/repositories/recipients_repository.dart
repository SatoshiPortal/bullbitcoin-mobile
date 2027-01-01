import 'package:primitives/primitives.dart';
import 'package:exchange/src/recipients/domain/entities/recipient.dart';
import 'package:exchange/src/domain/exchange_failure.dart';
import 'package:exchange/src/recipients/domain/entities/cad_biller.dart';
import 'package:exchange/src/recipients/domain/entities/recipient_details.dart';
import 'package:exchange/src/recipients/domain/entities/recipient_type.dart';
import 'package:meta/meta.dart';

import '../../../domain/exchange_environment.dart';

/// The repository is this feature's data boundary: it is the only place allowed
/// to catch, and it returns [Result] so nothing above it can receive — or
/// re-wrap — a raw exception.
abstract interface class RecipientsRepository {
  @useResult
  Future<Result<Recipient, RecipientsFailure>> saveRecipient(
    RecipientDetails recipientDetails, {
    bool isFiatRecipient = true,
    required ExchangeEnvironment environment,
  });

  @useResult
  Future<Result<void, RecipientsFailure>> updateInteracSecurityDetails({
    required String recipientId,
    required String email,
    required String? securityQuestion,
    required String? securityAnswer,
    required ExchangeEnvironment environment,
  });

  @useResult
  Future<
    Result<
      ({List<Recipient> recipients, int totalRecipients}),
      RecipientsFailure
    >
  >
  listRecipients({
    bool fiatOnly = true,
    required ExchangeEnvironment environment,
    int page = 1,
    int pageSize = 50,
    List<RecipientType>? recipientTypes,
    bool? isOwner,
    String? search,
  });

  @useResult
  Future<Result<List<CadBiller>, RecipientsFailure>> listCadBillers({
    required String searchTerm,
    required ExchangeEnvironment environment,
  });

  @useResult
  Future<Result<String, RecipientsFailure>> checkSinpe({
    required String phoneNumber,
    required ExchangeEnvironment environment,
  });
}
