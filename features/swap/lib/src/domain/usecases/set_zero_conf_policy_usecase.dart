import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart'
    show SwapsFailure, ZeroConfPolicy, ZeroConfPolicySettings;

class SetZeroConfPolicyUsecase {
  final ZeroConfPolicySettings _settings;

  const SetZeroConfPolicyUsecase(this._settings);

  @useResult
  Future<Result<void, SwapsFailure>> execute(
    ZeroConfPolicy policy, {
    required NetworkEnv environment,
  }) => _settings.saveZeroConf(policy, environment: environment);
}
