import 'package:primitives/primitives.dart' show Failure;

sealed class ScanningFailure extends Failure {
  const ScanningFailure();
}

final class NfcTransportFailure extends ScanningFailure {
  const NfcTransportFailure();
}

final class NfcFormatFailure extends ScanningFailure {
  const NfcFormatFailure();
}
