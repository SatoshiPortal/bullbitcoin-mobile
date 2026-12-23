import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart' show NetworkEnv, Result;

import '../entities/swap_failure.dart';
import '../entities/zero_conf_policy.dart';

/// The user's zero-conf choice, kept apart for each environment.
abstract interface class ZeroConfSettingRepository {
  @useResult
  Future<Result<ZeroConfPolicy, SwapsFailure>> read(NetworkEnv environment);

  @useResult
  Future<Result<void, SwapsFailure>> write(
    NetworkEnv environment,
    ZeroConfPolicy policy,
  );
}
