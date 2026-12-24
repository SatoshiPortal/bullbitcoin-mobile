import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

import '../public/shortcuts.dart';
import 'shortcut_presentation.dart';

class ShortcutsRow extends StatefulWidget {
  const ShortcutsRow({
    super.key,
    required this.cubit,
    required this.onAction,
    required this.onCustomize,
    this.unreadSupportMessages = 0,
  });

  final ShortcutsCubit cubit;
  final ValueChanged<Shortcut> onAction;
  final VoidCallback onCustomize;

  /// Shown on the support action, or on More while support sits behind it.
  final int unreadSupportMessages;

  @override
  State<ShortcutsRow> createState() => _ShortcutsRowState();
}

class _ShortcutsRowState extends State<ShortcutsRow> {
  late StreamSubscription<ShortcutsState> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.cubit.stream.listen((_) => _changed());
    widget.cubit.load();
  }

  @override
  void didUpdateWidget(ShortcutsRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      _subscription.cancel();
      _subscription = widget.cubit.stream.listen((_) => _changed());
      widget.cubit.load();
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ShortcutsLocalizations.of(context);
    final loading = widget.cubit.state.initialized == false;
    final amounts = BullAmountScope.maybeOf(context)?.snapshot;
    final amountsHidden = amounts?.hideAmounts ?? true;
    final layout = ShortcutsLayout.resolve(
      available: widget.cubit.state.available,
      selection: widget.cubit.state.selection,
      defaults: widget.cubit.state.defaults,
      moreOrder: widget.cubit.state.surface.moreOrder,
    );
    return WalletShortcutsCard(
      actions: [
        for (final action in layout.primary)
          (
            label: action.label(l10n, amountsHidden: amountsHidden),
            semanticLabel: action.fullLabel(l10n, amountsHidden: amountsHidden),
            icon: action.icon,
            disabled:
                loading ||
                (action == Shortcut.toggleAmounts && amounts?.isReady != true),
            badgeCount: action == Shortcut.support
                ? widget.unreadSupportMessages
                : 0,
            onPressed: () => widget.onAction(action),
          ),
      ],
      moreLabel: l10n.more,
      showMore: layout.more.isNotEmpty,
      loading: loading,
      moreBadgeCount: layout.more.contains(Shortcut.support)
          ? widget.unreadSupportMessages
          : 0,
      onMore: _showMore,
      onCustomize: widget.onCustomize,
    );
  }

  Future<void> _showMore() async {
    final result = await WalletShortcutsMoreSheet.show<_MoreChoice>(
      context: context,
      child: _MoreSheet(
        cubit: widget.cubit,
        unreadSupportMessages: widget.unreadSupportMessages,
      ),
    );
    if (!mounted || result == null) return;
    if (result.edit) {
      widget.onCustomize();
    } else if (result.action case final action?) {
      if (widget.cubit.state.available.contains(action)) {
        widget.onAction(action);
      }
    }
  }
}

class _MoreChoice {
  const _MoreChoice.action(this.action) : edit = false;
  const _MoreChoice.edit() : action = null, edit = true;
  final Shortcut? action;
  final bool edit;
}

/// The sheet owns its Navigator context, so closing it cannot pop WalletHome.
class _MoreSheet extends StatelessWidget {
  const _MoreSheet({required this.cubit, this.unreadSupportMessages = 0});

  final ShortcutsCubit cubit;
  final int unreadSupportMessages;

  @override
  Widget build(BuildContext context) => BullStreamValueBuilder<ShortcutsState>(
    stream: cubit.stream,
    initialValue: cubit.state,
    builder: (context, value) {
      final l10n = ShortcutsLocalizations.of(context);
      final amounts = BullAmountScope.maybeOf(context)?.snapshot;
      final amountsHidden = amounts?.hideAmounts ?? true;
      final actions = ShortcutsLayout.resolve(
        available: value.available,
        selection: value.selection,
        defaults: value.defaults,
        moreOrder: value.surface.moreOrder,
      ).more;
      void edit() => Navigator.pop(context, const _MoreChoice.edit());
      return WalletShortcutsMoreSheet(
        title: l10n.more,
        editLabel: l10n.edit,
        closeLabel: l10n.close,
        onEdit: edit,
        onClose: () => Navigator.pop(context),
        captions: [for (final action in actions) action.caption(l10n)],
        badgeLabel: l10n.newCount,
        actions: [
          for (final action in actions)
            (
              label: action.label(l10n, amountsHidden: amountsHidden),
              semanticLabel: action.fullLabel(
                l10n,
                amountsHidden: amountsHidden,
              ),
              icon: action.icon,
              disabled:
                  action == Shortcut.toggleAmounts && amounts?.isReady != true,
              badgeCount: action == Shortcut.support
                  ? unreadSupportMessages
                  : 0,
              onPressed: () =>
                  Navigator.pop(context, _MoreChoice.action(action)),
            ),
        ],
      );
    },
  );
}
