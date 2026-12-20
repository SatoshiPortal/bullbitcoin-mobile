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
    final colors = context.bull;
    final loc = BullUiLocalizations.of(context);
    return BullScaffold(
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.onSurface,
        surfaceTintColor: colors.background,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        ),
        title: Semantics(
          header: true,
          child: Text(
            loc.viewsPageTitle,
            style: TextStyle(color: colors.onSurface),
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (failureMessage case final message?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: BullAlertCard(title: message),
              ),
            for (final view in views)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _ViewTile(view: view),
              ),
            const SizedBox(height: 8),
            BullButton.primary(label: loc.viewsPageAdd, onPressed: onAdd),
            if (background case final data?) ...[
              const SizedBox(height: 24),
              _BackgroundBlock(data: data),
            ],
          ],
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
    final loc = BullUiLocalizations.of(context);
    return Semantics(
      container: true,
      selected: view.active,
      button: view.onActivate != null,
      child: BullBorderedTile(
        onTap: view.onActivate,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(view.name, style: context.bullType.body),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      BullBadge(
                        label: view.protected
                            ? loc.viewsPageProtected
                            : loc.viewsPageUnprotected,
                        background: colors.surfaceContainer,
                        foreground: colors.onSurface,
                      ),
                      if (view.active)
                        BullBadge(
                          label: loc.viewsPageActive,
                          background: colors.primary,
                          foreground: colors.onPrimary,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('view-rename-${view.id}'),
              tooltip: loc.viewsPageRename,
              icon: const Icon(Icons.edit_outlined),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: view.onRename,
            ),
            IconButton(
              key: ValueKey('view-delete-${view.id}'),
              tooltip: loc.viewsPageDelete,
              icon: const Icon(Icons.delete_outline),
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
    final loc = BullUiLocalizations.of(context);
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
