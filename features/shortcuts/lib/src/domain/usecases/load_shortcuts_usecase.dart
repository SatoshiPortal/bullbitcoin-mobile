import 'package:primitives/primitives.dart';

import '../shortcut.dart';
import '../shortcuts_failure.dart';
import '../shortcuts_repository.dart';

final class LoadShortcutsUsecase {
  const LoadShortcutsUsecase(this._repository);
  final ShortcutsRepository _repository;

  Future<Result<ShortcutSelection?, ShortcutsFailure>> execute() =>
      _repository.load();
}
