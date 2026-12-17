import 'package:primitives/primitives.dart';

sealed class ShortcutsFailure extends Failure {
  const ShortcutsFailure([super.logMessage]);
}

final class ShortcutsStorageFailure extends ShortcutsFailure {
  const ShortcutsStorageFailure([super.logMessage]);
}
