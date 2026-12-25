import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/bull_ui.dart';

class WalletShortcuts extends StatelessWidget {
  const WalletShortcuts({
    super.key,
    required this.shortcuts,
    required this.onAction,
    required this.onCustomize,
    this.unreadSupportMessages = 0,
  });
  final ShortcutsCubit shortcuts;
  final void Function(BuildContext, Shortcut) onAction;
  final void Function(BuildContext) onCustomize;
  final int unreadSupportMessages;

  @override
  Widget build(BuildContext context) => ShortcutsRow(
    cubit: shortcuts,
    onAction: (action) {
      if (shortcuts.state.available.contains(action)) {
        onAction(context, action);
      }
    },
    onCustomize: () => onCustomize(context),
    unreadSupportMessages: unreadSupportMessages,
  );
}
