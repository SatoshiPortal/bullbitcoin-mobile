import 'package:ark/ark.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../ark_autoswap_settings.dart';
import '../ark_failure.dart';

abstract interface class ArkAutoswapRepository {
  /// Null until the user has made a choice: nothing moves before that.
  @useResult
  Future<Result<ArkAutoswapSettings?, ArkFailure>> settings(
    ArkAccountId account,
  );
  @useResult
  Future<Result<void, ArkFailure>> saveSettings(
    ArkAccountId account,
    ArkAutoswapSettings settings,
  );
  @useResult
  Future<Result<ArkAutoswapTransfer?, ArkFailure>> transfer(
    ArkAccountId account,
  );
  @useResult
  Future<Result<void, ArkFailure>> saveTransfer(
    ArkAccountId account,
    ArkAutoswapTransfer? transfer,
  );
}
