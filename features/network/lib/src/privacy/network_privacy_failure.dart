import 'package:primitives/primitives.dart' show Failure;

sealed class NetworkPrivacyFailure extends Failure {
  const NetworkPrivacyFailure._(String super.logMessage);
}

final class NetworkPrivacyTorFailure extends NetworkPrivacyFailure {
  const NetworkPrivacyTorFailure() : super._('Tor transport was not applied');
}

final class NetworkPrivacyElectrumFailure extends NetworkPrivacyFailure {
  const NetworkPrivacyElectrumFailure()
    : super._('Electrum server was not applied');
}

final class NetworkPrivacyMempoolFailure extends NetworkPrivacyFailure {
  const NetworkPrivacyMempoolFailure()
    : super._('Mempool server was not applied');
}

final class NetworkPrivacyUnexpectedFailure extends NetworkPrivacyFailure {
  const NetworkPrivacyUnexpectedFailure()
    : super._('Could not complete the network privacy update');
}
