import 'package:primitives/primitives.dart' show Failure;

sealed class CoinsFailure extends Failure {
  const CoinsFailure([super.logMessage]);
}

final class CoinsLoadFailure extends CoinsFailure {
  const CoinsLoadFailure([super.logMessage]);
}

/// The wallet was being updated while its coins were read; reading again
/// shortly succeeds.
final class CoinsBusyFailure extends CoinsFailure {
  const CoinsBusyFailure([super.logMessage]);
}

final class CoinsFreezeFailure extends CoinsFailure {
  const CoinsFreezeFailure([super.logMessage]);
}

final class CoinsUnfreezeFailure extends CoinsFailure {
  const CoinsUnfreezeFailure([super.logMessage]);
}

final class CoinsLabelFailure extends CoinsFailure {
  const CoinsLabelFailure([super.logMessage]);
}

final class CoinsUnexpectedFailure extends CoinsFailure {
  const CoinsUnexpectedFailure([super.logMessage]);
}
