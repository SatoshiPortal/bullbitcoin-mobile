import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart';

import '../fee_source_settings_failure.dart';

final class LoadFeeSourceUsecase<T> {
  final Future<Result<T, FeesFailure>> Function({
    required BitcoinNetwork network,
  })
  _readSource;
  final Future<Result<BitcoinNetwork, Failure>> Function() _readBitcoinNetwork;

  const LoadFeeSourceUsecase(this._readSource, this._readBitcoinNetwork);

  Future<Result<T, FeeSourceSettingsFailure>> execute() async {
    final network = await _readBitcoinNetwork();
    if (network case Ok(:final value)) {
      return (await _readSource(network: value))
          .mapErr((_) => const FeeSourceSettingsLoadFailure());
    }
    return const Err(FeeSourceSettingsLoadFailure());
  }
}
