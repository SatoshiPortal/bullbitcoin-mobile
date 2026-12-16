import 'package:fees/fees.dart';
import 'package:primitives/primitives.dart';

import '../fee_source_settings_failure.dart';

class LoadFeeSourceUsecase {
  final Fees _fees;
  final Future<Result<BitcoinNetwork, Failure>> Function() _readBitcoinNetwork;

  const LoadFeeSourceUsecase(this._fees, this._readBitcoinNetwork);

  Future<Result<FeeSource, FeeSourceSettingsFailure>> execute() async {
    final network = await _readBitcoinNetwork();
    if (network case Ok(:final value)) {
      return (await _fees.readSource(network: value))
          .mapErr((_) => const FeeSourceSettingsLoadFailure());
    }
    return const Err(FeeSourceSettingsLoadFailure());
  }
}
