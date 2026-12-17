import 'package:bull_ui/bull_ui.dart';

typedef WalletQuickAction = ({
  String label,
  String semanticLabel,
  IconData icon,
  bool disabled,
  int badgeCount,
  VoidCallback onPressed,
});

/// The quick-action card used by the Wallet and Exchange home headers.
class WalletQuickActionsCard extends StatelessWidget {
  const WalletQuickActionsCard({
    super.key,
    required this.actions,
    required this.moreLabel,
    required this.showMore,
    required this.loading,
    required this.moreBadgeCount,
    required this.onMore,
    required this.onCustomize,
  });

  final List<WalletQuickAction> actions;
  final String moreLabel;
  final bool showMore;
  final bool loading;
  final int moreBadgeCount;
  final VoidCallback onMore;
  final VoidCallback onCustomize;

  @override
  Widget build(BuildContext context) => BullQuickActionBar(
    children: [
      for (final action in actions) _actionButton(action, onCustomize),
      if (showMore)
        BullQuickAction(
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

/// Presents the complement of the quick actions pinned to the home card.
class WalletQuickActionsMoreSheet extends StatelessWidget {
  const WalletQuickActionsMoreSheet({
    super.key,
    required this.title,
    required this.editLabel,
    required this.closeLabel,
    required this.actions,
    required this.onEdit,
    required this.onClose,
    required this.footer,
  });

  final String title;
  final String editLabel;
  final String closeLabel;
  final List<WalletQuickAction> actions;
  final VoidCallback onEdit;
  final VoidCallback onClose;
  final Widget? footer;

  static Future<T?> show<T>({
    required BuildContext context,
    required Widget child,
  }) => BullBottomSheet.show<T>(context: context, child: child);

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: context.bull.border,
                  borderRadius: BorderRadius.circular(context.bullShapes.badge),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: BullText(title, style: context.bullType.title)),
                BullInlineTextButton(
                  onPressed: onEdit,
                  child: BullText(editLabel, style: context.bullType.label),
                ),
                BullInlineIconButton(
                  tooltip: closeLabel,
                  onPressed: onClose,
                  icon: const BullIcon(BullIcons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            BullQuickActionGrid(
              children: [
                for (final action in actions) _actionButton(action, onEdit),
              ],
            ),
            ?footer,
          ],
        ),
      ),
    ),
  );
}

Widget _actionButton(WalletQuickAction action, VoidCallback onLongPress) =>
    BullQuickAction(
      label: action.label,
      semanticLabel: action.semanticLabel,
      icon: action.icon,
      disabled: action.disabled,
      badgeCount: action.badgeCount,
      onPressed: action.onPressed,
      onLongPress: onLongPress,
    );
