import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';
import 'package:swaps/swaps.dart'
    show SwapsFailure, ZeroConfPolicy, ZeroConfPolicySettings;

class GetZeroConfPolicyUsecase {
  final ZeroConfPolicySettings _settings;

  const GetZeroConfPolicyUsecase(this._settings);

  @useResult
  Future<Result<ZeroConfPolicy, SwapsFailure>> execute(
    NetworkEnv environment,
  ) => _settings.readZeroConf(environment: environment);
}
