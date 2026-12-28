import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/shortcuts_localizations.dart';

typedef WalletShortcut = ({
  String label,
  String semanticLabel,
  IconData icon,
  bool disabled,
  VoidCallback onPressed,
});

/// The shortcut card used by the Wallet home header.
class WalletShortcutsCard extends StatelessWidget {
  const WalletShortcutsCard({
    super.key,
    required this.actions,
    required this.showMore,
    required this.loading,
    required this.onMore,
    required this.onCustomize,
  });

  final List<WalletShortcut> actions;
  final bool showMore;
  final bool loading;
  final VoidCallback onMore;
  final VoidCallback onCustomize;

  @override
  Widget build(BuildContext context) => BullShortcutBar(
    children: [
      for (final action in actions) _actionButton(action, onCustomize),
      if (showMore)
        BullShortcut(
          label: ShortcutsLocalizations.of(context).more,
          icon: BullIcons.moreHoriz,
          outlined: true,
          disabled: loading,
          onPressed: onMore,
          onLongPress: onCustomize,
        ),
    ],
  );
}

/// Presents the shortcuts that are not pinned to the home card (prototype
/// `h-more`): one row per shortcut, with what it does.
class WalletShortcutsMoreSheet extends StatelessWidget {
  const WalletShortcutsMoreSheet({
    super.key,
    required this.actions,
    this.captions = const [],
    required this.onEdit,
    required this.onClose,
  });

  final List<WalletShortcut> actions;

  /// What each action does: `captions[i]` describes `actions[i]`; null or
  /// missing shows the name alone.
  final List<String?> captions;

  final VoidCallback onEdit;
  final VoidCallback onClose;

  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
  }) => BullBottomSheet.show<T>(context: context, child: child);

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: ShortcutsLocalizations.of(context).more,
    close: BullSheetCloseAction(
      tooltip: ShortcutsLocalizations.of(context).close,
      onPressed: onClose,
    ),
    headerAction: BullTextLink(
      text: ShortcutsLocalizations.of(context).edit,
      bold: true,
      onTap: onEdit,
    ),
    body: BullListGroup(
      children: [
        for (final (i, action) in actions.indexed)
          _row(action, i < captions.length ? captions[i] : null),
      ],
    ),
  );

  Widget _row(WalletShortcut action, String? caption) {
    // A row has room for the full name ("Hide amounts", not "Hide").
    return BullListRow(
      title: action.semanticLabel,
      subtitle: caption,
      icon: action.icon,
      density: BullListRowDensity.compact,
      enabled: !action.disabled,
      showChevron: false,
      onTap: action.onPressed,
    );
  }
}

Widget _actionButton(WalletShortcut action, VoidCallback onLongPress) =>
    BullShortcut(
      label: action.label,
      semanticLabel: action.semanticLabel,
      icon: action.icon,
      disabled: action.disabled,
      onPressed: action.onPressed,
      onLongPress: onLongPress,
    );
