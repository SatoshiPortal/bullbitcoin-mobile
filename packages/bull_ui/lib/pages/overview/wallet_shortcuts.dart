import 'package:bull_ui/bull_ui.dart';

typedef WalletShortcut = ({
  String label,
  String semanticLabel,
  IconData icon,
  bool disabled,
  int badgeCount,
  VoidCallback onPressed,
});

/// The shortcut card used by the Wallet and Exchange home headers.
class WalletShortcutsCard extends StatelessWidget {
  const WalletShortcutsCard({
    super.key,
    required this.actions,
    required this.moreLabel,
    required this.showMore,
    required this.loading,
    required this.moreBadgeCount,
    required this.onMore,
    required this.onCustomize,
  });

  final List<WalletShortcut> actions;
  final String moreLabel;
  final bool showMore;
  final bool loading;
  final int moreBadgeCount;
  final VoidCallback onMore;
  final VoidCallback onCustomize;

  @override
  Widget build(BuildContext context) => BullShortcutBar(
    children: [
      for (final action in actions) _actionButton(action, onCustomize),
      if (showMore)
        BullShortcut(
          label: moreLabel,
          icon: BullIcons.moreHoriz,
          outlined: true,
          disabled: loading,
          badgeCount: moreBadgeCount,
          onPressed: onMore,
          onLongPress: onCustomize,
        ),
    ],
  );
}

/// Presents the shortcuts that are not pinned to the home card (prototype
/// `h-more`, `ex-more`): one row per shortcut, with what it does.
class WalletShortcutsMoreSheet extends StatelessWidget {
  const WalletShortcutsMoreSheet({
    super.key,
    required this.title,
    required this.editLabel,
    required this.closeLabel,
    required this.actions,
    this.captions = const [],
    this.badgeLabel,
    required this.onEdit,
    required this.onClose,
    required this.footer,
  });

  final String title;
  final String editLabel;
  final String closeLabel;
  final List<WalletShortcut> actions;

  /// What each action does: `captions[i]` describes `actions[i]`; null or
  /// missing shows the name alone.
  final List<String?> captions;

  /// The pill for an action's unread count ("2 new"); without it the count
  /// alone is shown.
  final String Function(int count)? badgeLabel;
  final VoidCallback onEdit;
  final VoidCallback onClose;
  final Widget? footer;

  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
  }) => BullBottomSheet.show<T>(context: context, child: child);

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: title,
    close: BullSheetCloseAction(tooltip: closeLabel, onPressed: onClose),
    headerAction: BullTextLink(text: editLabel, bold: true, onTap: onEdit),
    body: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullListGroup(
          children: [
            for (final (i, action) in actions.indexed)
              _row(context, action, i < captions.length ? captions[i] : null),
          ],
        ),
        ?footer,
      ],
    ),
  );

  Widget _row(BuildContext context, WalletShortcut action, String? caption) {
    final count = action.badgeCount;
    // A row has room for the full name ("Hide amounts", not "Hide").
    final row = BullListRow(
      title: action.semanticLabel,
      subtitle: caption,
      icon: action.icon,
      density: BullListRowDensity.compact,
      enabled: !action.disabled,
      showChevron: false,
      trailing: count > 0
          ? BullBadge(
              label: badgeLabel?.call(count) ?? '$count',
              uppercase: true,
              background: context.bull.primary,
              foreground: context.bull.onPrimary,
            )
          : null,
      onTap: action.onPressed,
    );
    if (count == 0) return row;
    // The badge belongs to the row: one button announces both.
    return MergeSemantics(
      child: Semantics(button: true, enabled: !action.disabled, child: row),
    );
  }
}

Widget _actionButton(WalletShortcut action, VoidCallback onLongPress) =>
    BullShortcut(
      label: action.label,
      semanticLabel: action.semanticLabel,
      icon: action.icon,
      disabled: action.disabled,
      badgeCount: action.badgeCount,
      onPressed: action.onPressed,
      onLongPress: onLongPress,
    );
