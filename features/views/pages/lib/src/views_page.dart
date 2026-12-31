import '../generated/l10n/views_localizations.dart' show ViewsLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ViewsRowData = ({
  String id,
  String name,
  bool protected,
  bool active,
  VoidCallback? onActivate,
  VoidCallback? onRename,
  VoidCallback? onDelete,
});

typedef ViewsBackgroundData = ({bool enabled, ValueChanged<bool>? onChanged});

final class ViewsPage extends StatelessWidget {
  final List<ViewsRowData> views;
  final String? failureMessage;
  final ViewsBackgroundData? background;
  final VoidCallback onBack;
  final VoidCallback? onAdd;

  const ViewsPage({
    required this.views,
    required this.onBack,
    required this.onAdd,
    required this.failureMessage,
    required this.background,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ViewsLocalizations.of(context);
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(title: loc.viewsPageTitle, onBack: onBack),
      ),
      body: SafeArea(
        child: BullPinnedActions(
          actions: BullButton.primary(
            label: loc.viewsPageAdd,
            uppercase: true,
            onPressed: onAdd,
          ),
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
                children: [for (final view in views) _ViewTile(view: view)],
              ),
              if (background case final data?) ...[
                const Gap(BullSpacing.xl),
                _BackgroundBlock(data: data),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

final class _ViewTile extends StatelessWidget {
  final ViewsRowData view;

  const _ViewTile({required this.view});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final loc = ViewsLocalizations.of(context);
    return Semantics(
      container: true,
      selected: view.active,
      button: view.onActivate != null,
      child: BullListRow(
        title: view.name,
        subtitle: view.protected
            ? loc.viewsPageProtected
            : loc.viewsPageUnprotected,
        onTap: view.onActivate,
        showChevron: false,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (view.active) ...[
              BullBadge(
                label: loc.viewsPageActive,
                background: colors.primary,
                foreground: colors.onPrimary,
              ),
              const Gap(BullSpacing.xs),
            ],
            IconButton(
              key: ValueKey('view-rename-${view.id}'),
              tooltip: loc.viewsPageRename,
              icon: BullIcon(BullIcons.edit, size: 20, color: colors.textMuted),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: view.onRename,
            ),
            IconButton(
              key: ValueKey('view-delete-${view.id}'),
              tooltip: loc.viewsPageDelete,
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

  const _BackgroundBlock({required this.data});

  @override
  Widget build(BuildContext context) {
    final loc = ViewsLocalizations.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  loc.viewsPageBackgroundTitle,
                  style: context.bullType.body,
                ),
                const SizedBox(height: 4),
                Text(
                  loc.viewsPageBackgroundBody,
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
