import 'package:ark/ark.dart';
import 'package:primitives/primitives.dart';

import '../ark_busy_wait.dart';
import '../ark_failure.dart';
import '../repositories/ark_repository.dart';

/// Asks the Ark server when its next round starts. Each call reaches the
/// server, so callers fetch once and count down locally. Opening Ark also
/// refreshes it, which holds the wallet for a moment.
final class ReadArkNextRoundUsecase {
  final ArkRepository _repository;
  final Future<void> Function(Duration)? _wait;
  const ReadArkNextRoundUsecase(this._repository, {this._wait});
  Future<Result<DateTime, ArkFailure>> execute(ArkAccountId account) =>
      waitWhileArkBusy(() => _repository.nextRound(account), wait: _wait);
}
