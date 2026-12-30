import 'package:coins/src/domain/coins_failure.dart';
import 'package:coins_pages/coins_pages.dart' show CoinsPageError;

extension CoinsFailurePageError on CoinsFailure {
  CoinsPageError toPageError() => switch (this) {
    CoinsLoadFailure() || CoinsBusyFailure() => CoinsPageError.loadFailed,
    CoinsFreezeFailure() => CoinsPageError.freezeFailed,
    CoinsUnfreezeFailure() => CoinsPageError.unfreezeFailed,
    CoinsLabelFailure() ||
    CoinsUnexpectedFailure() => CoinsPageError.somethingWentWrong,
  };
}
