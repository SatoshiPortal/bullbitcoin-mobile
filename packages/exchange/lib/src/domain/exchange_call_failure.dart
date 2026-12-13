part of 'exchange_failure.dart';

/// Why the exchange refused a call: codes only, never the server's text,
/// which can quote account details.
sealed class ExchangeRefusal {
  final int? rpcCode;
  final String? apiCode;
  final int? httpStatus;

  const ExchangeRefusal({this.rpcCode, this.apiCode, this.httpStatus});
}

/// The exchange refused an order for its amount: [limit] names the bound it
/// broke, in the currency it names.
final class OrderLimitRefusal extends ExchangeRefusal {
  final ExchangeOrderLimit limit;

  const OrderLimitRefusal(
    this.limit, {
    super.rpcCode,
    super.apiCode,
    super.httpStatus,
  });

  @override
  bool operator ==(Object other) =>
      other is OrderLimitRefusal &&
      other.limit == limit &&
      other.rpcCode == rpcCode &&
      other.apiCode == apiCode &&
      other.httpStatus == httpStatus;

  @override
  int get hashCode => Object.hash(limit, rpcCode, apiCode, httpStatus);

  @override
  String toString() =>
      'OrderLimitRefusal(limit: $limit, rpcCode: $rpcCode, '
      'apiCode: $apiCode, httpStatus: $httpStatus)';
}

/// The exchange refused a Confidential SEPA payout because the recipient's
/// virtual payee is not active.
final class PayeeInactiveRefusal extends ExchangeRefusal {
  const PayeeInactiveRefusal({super.rpcCode, super.apiCode, super.httpStatus});

  @override
  bool operator ==(Object other) =>
      other is PayeeInactiveRefusal &&
      other.rpcCode == rpcCode &&
      other.apiCode == apiCode &&
      other.httpStatus == httpStatus;

  @override
  int get hashCode =>
      Object.hash(PayeeInactiveRefusal, rpcCode, apiCode, httpStatus);

  @override
  String toString() =>
      'PayeeInactiveRefusal(rpcCode: $rpcCode, apiCode: $apiCode, '
      'httpStatus: $httpStatus)';
}

/// The exchange refused a request because one or more fields failed
/// validation: each entry maps a safe field path to its `ERR_VALIDATION_`
/// code.
final class FieldValidationRefusal extends ExchangeRefusal {
  final Map<String, String> fields;

  const FieldValidationRefusal(
    this.fields, {
    super.rpcCode,
    super.apiCode,
    super.httpStatus,
  });

  @override
  bool operator ==(Object other) =>
      other is FieldValidationRefusal &&
      other.rpcCode == rpcCode &&
      other.apiCode == apiCode &&
      other.httpStatus == httpStatus &&
      other.fields.length == fields.length &&
      fields.entries.every((e) => other.fields[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    rpcCode,
    apiCode,
    httpStatus,
    Object.hashAllUnordered(
      fields.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() =>
      'FieldValidationRefusal(fields: ${fields.keys.toList()}, '
      'rpcCode: $rpcCode, apiCode: $apiCode, httpStatus: $httpStatus)';
}

/// The exchange refused a call without a more specific structured reason.
final class GenericRefusal extends ExchangeRefusal {
  const GenericRefusal({super.rpcCode, super.apiCode, super.httpStatus});

  @override
  bool operator ==(Object other) =>
      other is GenericRefusal &&
      other.rpcCode == rpcCode &&
      other.apiCode == apiCode &&
      other.httpStatus == httpStatus;

  @override
  int get hashCode => Object.hash(GenericRefusal, rpcCode, apiCode, httpStatus);

  @override
  String toString() =>
      'GenericRefusal(rpcCode: $rpcCode, apiCode: $apiCode, '
      'httpStatus: $httpStatus)';
}

/// The currency unit of an [ExchangeOrderLimit].
sealed class LimitCurrency {
  const LimitCurrency();

  /// The currency code to display.
  String get code;

  /// Parses a wire currency code into a typed [LimitCurrency].
  factory LimitCurrency.parse(String raw) {
    final normalized = raw.trim().toUpperCase();
    for (final fiat in FiatCurrency.values) {
      if (fiat.code == normalized) return FiatLimitCurrency(fiat);
    }
    if (normalized == 'BTC' || normalized == 'LBTC') {
      return BitcoinLimitCurrency(normalized);
    }
    return UnknownLimitCurrency(raw);
  }
}

/// A fiat currency traded by the exchange.
final class FiatLimitCurrency extends LimitCurrency {
  final FiatCurrency fiat;

  const FiatLimitCurrency(this.fiat);

  @override
  String get code => fiat.code;

  @override
  bool operator ==(Object other) =>
      other is FiatLimitCurrency && other.fiat == fiat;

  @override
  int get hashCode => Object.hash(FiatLimitCurrency, fiat);

  @override
  String toString() => fiat.code;
}

/// A Bitcoin unit (`BTC` or `LBTC`).
final class BitcoinLimitCurrency extends LimitCurrency {
  @override
  final String code;

  const BitcoinLimitCurrency([this.code = 'BTC']);

  @override
  bool operator ==(Object other) =>
      other is BitcoinLimitCurrency && other.code == code;

  @override
  int get hashCode => Object.hash(BitcoinLimitCurrency, code);

  @override
  String toString() => code;
}

/// A wire currency code unrecognized as fiat or Bitcoin.
final class UnknownLimitCurrency extends LimitCurrency {
  @override
  final String code;

  const UnknownLimitCurrency(this.code);

  @override
  bool operator ==(Object other) =>
      other is UnknownLimitCurrency && other.code == code;

  @override
  int get hashCode => Object.hash(UnknownLimitCurrency, code);

  @override
  String toString() => code;
}

/// The order amount bound the exchange refused an order for.
final class ExchangeOrderLimit {
  final ExchangeOrderAmountBound bound;
  final double amount;
  final LimitCurrency currency;

  const ExchangeOrderLimit(this.bound, this.amount, this.currency);

  @override
  bool operator ==(Object other) =>
      other is ExchangeOrderLimit &&
      other.bound == bound &&
      other.amount == amount &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(bound, amount, currency);

  @override
  String toString() =>
      'ExchangeOrderLimit(${bound.name}, $amount ${currency.code})';
}

/// Why a call never left the app.
enum ExchangeNotSentReason {
  /// No API key is stored.
  signedOut,

  /// The stored API key could not be read.
  credentialUnavailable,

  /// The session changed (environment or sign-in) before the request was
  /// sent.
  sessionChanged,

  /// The connection failed before the request was sent, or the exchange is
  /// not available in this environment.
  unreachable,
}

/// Why a read has no usable session.
enum ExchangeSessionRejection {
  /// The server answered HTTP 401 to the request's key.
  server,

  /// No API key is stored.
  signedOut,

  /// The stored API key could not be read.
  credentialUnavailable,

  /// The session the read was started for ended before it was answered
  /// (sign-out, another sign-in, or an environment switch).
  sessionChanged,
}

/// What reading one resource can fail with. A read answers
/// `Result<T, ExchangeReadFailure>`: [Ok] holds the value, and nothing else
/// is ever read as one.
sealed class ExchangeReadFailure implements ExchangeFailure {}

/// What a write (create, confirm, accelerate, save) can fail with. A write
/// answers `Result<T, ExchangeWriteFailure>`.
///
/// [ExchangeWriteOutcomeUnknownFailure] means the write may have happened:
/// read the resource again before offering the write again.
sealed class ExchangeWriteFailure implements ExchangeGatedWriteFailure {}

/// What a financial write run through the account's write gate can fail
/// with: any [ExchangeWriteFailure], or [ExchangeWriteBusyFailure] when the
/// gate refused it and nothing was sent. A gated write answers
/// `Result<T, ExchangeGatedWriteFailure>`.
sealed class ExchangeGatedWriteFailure implements ExchangeFailure {}

/// What reading one page of a list can fail with. A failure is never an
/// empty page.
sealed class ExchangeListFailure implements ExchangeFailure {}

/// The server answered that there is no such resource.
final class ExchangeMissingFailure extends ExchangeFailure
    implements ExchangeReadFailure {
  const ExchangeMissingFailure();
}

/// No usable answer: the network failed ([isNetwork]) or the server failed.
/// [reason] is log-safe.
final class ExchangeUnreachableFailure extends ExchangeFailure
    implements ExchangeReadFailure, ExchangeListFailure {
  final bool isNetwork;
  final String reason;

  const ExchangeUnreachableFailure(this.reason, {required this.isNetwork})
    : super(reason);
}

/// The server answered, but the answer could not be read. [reason] is
/// log-safe.
final class ExchangeMalformedFailure extends ExchangeFailure
    implements ExchangeReadFailure {
  final String reason;

  const ExchangeMalformedFailure(this.reason) : super(reason);
}

/// The call has no usable session: the server answered HTTP 401 to its key
/// ([ExchangeSessionRejection.server]), or the session it was started for is
/// gone ([why]). Only a server rejection may expire a session automatically.
final class ExchangeSessionRejectedFailure extends ExchangeFailure
    implements ExchangeReadFailure, ExchangeWriteFailure, ExchangeListFailure {
  final ExchangeSessionRejection why;

  const ExchangeSessionRejectedFailure(this.why, [super.logMessage]);
}

/// The exchange refused the write for [reason]: it did not happen.
final class ExchangeWriteRefusedFailure extends ExchangeFailure
    implements ExchangeWriteFailure {
  final ExchangeRefusal reason;

  const ExchangeWriteRefusedFailure(this.reason);
}

/// The request may have reached the server, but its answer is lost or could
/// not be read. [reason] is log-safe.
final class ExchangeWriteOutcomeUnknownFailure extends ExchangeFailure
    implements ExchangeWriteFailure {
  final String reason;

  const ExchangeWriteOutcomeUnknownFailure(this.reason) : super(reason);
}

/// The write never left the app, for [reason].
final class ExchangeWriteNotSentFailure extends ExchangeFailure
    implements ExchangeWriteFailure {
  final ExchangeNotSentReason reason;

  const ExchangeWriteNotSentFailure(this.reason);
}

/// Why the wallet could not build (prepare and sign) a payin. Nothing was
/// sent.
enum PayinBuildProblem {
  insufficientFunds,
  feeTooLow,
  walletBusy,
  consolidationRequired,
  signingRefused,
  notAuthorized,
  invalid,
  unexpected,
}

/// The wallet could not build (prepare and sign) the payin of an order, for
/// [problem]. Nothing was sent.
final class ExchangePayinBuildFailure extends ExchangeFailure {
  final PayinBuildProblem problem;

  const ExchangePayinBuildFailure(this.problem);
}
