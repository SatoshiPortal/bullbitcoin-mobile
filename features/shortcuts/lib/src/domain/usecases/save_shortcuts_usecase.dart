import 'package:primitives/primitives.dart';

import '../shortcut.dart';
import '../shortcuts_failure.dart';
import '../shortcuts_repository.dart';

final class SaveShortcutsUsecase {
  const SaveShortcutsUsecase(this._repository);
  final ShortcutsRepository _repository;

  Future<Result<void, ShortcutsFailure>> execute(ShortcutSelection selection) =>
      _repository.save(selection);
}
