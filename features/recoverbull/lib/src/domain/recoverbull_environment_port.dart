import 'package:primitives/primitives.dart';

import 'recoverbull_failure.dart';

abstract interface class RecoverBullEnvironmentPort {
  Future<Result<BitcoinNetwork, RecoverBullFailure>> currentNetwork();

  /// Fires when the active network may have changed, so network-scoped state
  /// can be re-read even though no owner row changed. Never emits a value on
  /// listen, and never carries another owner's failure.
  Stream<void> get networkChanges;
}
