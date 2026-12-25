import '../src/data/shortcuts_storage.dart';
import '../src/data/shortcuts_repository_impl.dart';
import '../src/domain/shortcut.dart';
import '../src/domain/shortcuts_repository.dart';
import '../src/domain/usecases/load_shortcuts_usecase.dart';
import '../src/domain/usecases/reset_shortcuts_usecase.dart';
import '../src/domain/usecases/save_shortcuts_usecase.dart';
import '../src/presentation/shortcuts_cubit.dart';

ShortcutsCubit createShortcutsCubit({
  ShortcutsStorage storage = const SharedPreferencesShortcutsStorage(),
  required void Function(String) warning,
  required Stream<bool> exchangeVisible,
  Stream<bool> exchangeEntry = const Stream.empty(),
  List<Shortcut> defaults = ShortcutsLayout.defaults,
  ShortcutsSurface surface = ShortcutsSurface.wallet,
}) {
  final repository = ShortcutsRepositoryImpl(storage, surface: surface);
  return ShortcutsCubit(
    load: LoadShortcutsUsecase(repository),
    save: SaveShortcutsUsecase(repository),
    reset: ResetShortcutsUsecase(repository),
    warning: warning,
    exchangeVisible: exchangeVisible,
    exchangeEntry: exchangeEntry,
    defaults: defaults,
    surface: surface,
  );
}
