import 'package:primitives/primitives.dart';

import '../shortcuts_failure.dart';
import '../shortcuts_repository.dart';

final class DismissExchangePromptUsecase {
  const DismissExchangePromptUsecase(this._repository);
  final ShortcutsRepository _repository;

  Future<Result<void, ShortcutsFailure>> execute() =>
      _repository.dismissExchangePrompt();
}
