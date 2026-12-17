import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart';

import '../fee_source_settings_failure.dart';

class LoadFeeSourceUsecase {
  final Fees _fees;
  final Future<Result<BitcoinNetwork, Failure>> Function() _readBitcoinNetwork;

  const LoadFeeSourceUsecase(this._fees, this._readBitcoinNetwork);

  Future<Result<FeeSource, FeeSourceSettingsFailure>> execute() =>
      _read((network) => _fees.readSource(network: network));

  Future<
    Result<
      ({FeeSource selected, FeeSource defaultSource}),
      FeeSourceSettingsFailure
    >
  >
  executeWithDefault() =>
      _read((network) => _fees.readSourceSettings(network: network));

  Future<Result<T, FeeSourceSettingsFailure>> _read<T>(
    Future<Result<T, FeesFailure>> Function(BitcoinNetwork) readSource,
  ) async {
    final network = await _readBitcoinNetwork();
    if (network case Ok(:final value)) {
      return (await readSource(value))
          .mapErr((_) => const FeeSourceSettingsLoadFailure());
    }
    return const Err(FeeSourceSettingsLoadFailure());
  }
}
