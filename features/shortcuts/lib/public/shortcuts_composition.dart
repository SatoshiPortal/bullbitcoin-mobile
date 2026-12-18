import '../src/data/shortcuts_storage.dart';
import '../src/data/shortcuts_repository_impl.dart';
import '../src/domain/shortcut.dart';
import '../src/domain/shortcuts_repository.dart';
import '../src/domain/usecases/dismiss_exchange_prompt_usecase.dart';
import '../src/domain/usecases/load_exchange_prompt_dismissed_usecase.dart';
import '../src/domain/usecases/load_shortcuts_usecase.dart';
import '../src/domain/usecases/reset_shortcuts_usecase.dart';
import '../src/domain/usecases/save_shortcuts_usecase.dart';
import '../src/presentation/exchange_prompt_cubit.dart';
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

ExchangePromptCubit createExchangePromptCubit({
  ShortcutsStorage storage = const SharedPreferencesShortcutsStorage(),
  required void Function(String) warning,
  required Stream<bool> offered,
}) {
  final repository = ShortcutsRepositoryImpl(storage);
  return ExchangePromptCubit(
    load: LoadExchangePromptDismissedUsecase(repository),
    dismiss: DismissExchangePromptUsecase(repository),
    warning: warning,
    offered: offered,
  );
}
