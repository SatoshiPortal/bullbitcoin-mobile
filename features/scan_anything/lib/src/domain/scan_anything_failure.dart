import 'package:primitives/primitives.dart' show Failure;

sealed class ScanAnythingFailure extends Failure {
  const ScanAnythingFailure([super.logMessage]);
}

final class ScanAnythingEmptyInputFailure extends ScanAnythingFailure {
  const ScanAnythingEmptyInputFailure();
}

/// The text is not anything the app knows how to use.
final class ScanAnythingUnrecognizedFailure extends ScanAnythingFailure {
  const ScanAnythingUnrecognizedFailure();
}

/// A multi-part code was complete but did not hold a transaction or PSBT.
final class ScanAnythingMultipartFailure extends ScanAnythingFailure {
  const ScanAnythingMultipartFailure();
}

/// The explorer link could not be built from the configured server.
final class ScanAnythingExplorerFailure extends ScanAnythingFailure {
  const ScanAnythingExplorerFailure([super.logMessage]);
}

final class ScanAnythingUnexpectedFailure extends ScanAnythingFailure {
  const ScanAnythingUnexpectedFailure([super.logMessage]);
}
