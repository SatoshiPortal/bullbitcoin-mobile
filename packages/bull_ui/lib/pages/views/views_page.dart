import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ViewsRowData = ({
  String id,
  String name,
  String protectionLabel,
  bool active,
  VoidCallback? onActivate,
  VoidCallback? onRename,
  VoidCallback? onDelete,
});

typedef ViewsBackgroundData = ({bool enabled, ValueChanged<bool>? onChanged});

typedef ViewsCopy = ({
  String title,
  String backLabel,
  String addLabel,
  String renameLabel,
  String deleteLabel,
  String activeLabel,
  String backgroundTitle,
  String backgroundDescription,
});

final class ViewsPage extends StatelessWidget {
  final ViewsCopy copy;
  final List<ViewsRowData> views;
  final String? failureMessage;
  final ViewsBackgroundData? background;
  final VoidCallback onBack;
  final VoidCallback? onAdd;

  const ViewsPage({
    required this.copy,
    required this.views,
    required this.onBack,
    required this.onAdd,
    this.failureMessage,
    this.background,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: copy.title, onBack: onBack),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(
            horizontal: BullSpacing.page,
            vertical: BullSpacing.md,
          ),
          children: [
            if (failureMessage case final message?) ...[
              BullNotice(body: message, tone: BullNoticeTone.error),
              const Gap(BullSpacing.md),
            ],
            BullListGroup(
              children: [
                for (final view in views) _ViewTile(view: view, copy: copy),
              ],
            ),
            const Gap(BullSpacing.lg),
            BullButton.primary(
              label: copy.addLabel,
              uppercase: true,
              onPressed: onAdd,
            ),
            if (background case final data?) ...[
              const Gap(BullSpacing.xl),
              _BackgroundBlock(data: data, copy: copy),
            ],
          ],
        ),
      ),
    );
  }
}

final class _ViewTile extends StatelessWidget {
  final ViewsRowData view;
  final ViewsCopy copy;

  const _ViewTile({required this.view, required this.copy});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      container: true,
      selected: view.active,
      button: view.onActivate != null,
      child: BullListRow(
        title: view.name,
        subtitle: view.protectionLabel,
        onTap: view.onActivate,
        showChevron: false,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (view.active) ...[
              BullBadge(
                label: copy.activeLabel,
                background: colors.primary,
                foreground: colors.onPrimary,
              ),
              const Gap(BullSpacing.xs),
            ],
            IconButton(
              key: ValueKey('view-rename-${view.id}'),
              tooltip: copy.renameLabel,
              icon: BullIcon(BullIcons.edit, size: 20, color: colors.textMuted),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: view.onRename,
            ),
            IconButton(
              key: ValueKey('view-delete-${view.id}'),
              tooltip: copy.deleteLabel,
              icon: BullIcon(
                BullIcons.deleteOutline,
                size: 20,
                color: colors.textMuted,
              ),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: view.onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

final class _BackgroundBlock extends StatelessWidget {
  final ViewsBackgroundData data;
  final ViewsCopy copy;

  const _BackgroundBlock({required this.data, required this.copy});

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(copy.backgroundTitle, style: context.bullType.body),
                const SizedBox(height: 4),
                Text(
                  copy.backgroundDescription,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          BullSwitch(value: data.enabled, onChanged: data.onChanged),
        ],
      ),
    );
  }
}
