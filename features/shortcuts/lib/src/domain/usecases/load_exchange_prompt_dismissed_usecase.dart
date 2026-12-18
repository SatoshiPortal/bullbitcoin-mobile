import 'package:primitives/primitives.dart';

import '../shortcuts_failure.dart';
import '../shortcuts_repository.dart';

final class LoadExchangePromptDismissedUsecase {
  const LoadExchangePromptDismissedUsecase(this._repository);
  final ShortcutsRepository _repository;

  Future<Result<bool, ShortcutsFailure>> execute() =>
      _repository.exchangePromptDismissed();
}
