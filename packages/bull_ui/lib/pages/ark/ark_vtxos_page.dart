import 'package:bull_ui/bull_ui.dart';

final class ArkVtxosData {
  final String? warning;
  final String? emptyLabel;
  final String noneLabel;
  final List<ArkVtxoFilterData> filters;
  final ArkVtxoSummaryData? summary;
  final List<ArkVtxoRowData> rows;

  const ArkVtxosData({
    required this.warning,
    required this.emptyLabel,
    required this.noneLabel,
    required this.filters,
    required this.summary,
    required this.rows,
  });
}

final class ArkVtxosCopy {
  final String vtxosTotalInArk;
  final String vtxosEmptyBody;
  final String vtxosBoardToArk;
  final String vtxos;
  final String filterTooltip;

  const ArkVtxosCopy({
    required this.vtxosTotalInArk,
    required this.vtxosEmptyBody,
    required this.vtxosBoardToArk,
    required this.vtxos,
    required this.filterTooltip,
  });
}

class ArkVtxosPage extends StatelessWidget {
  final ArkVtxosData data;
  final ArkVtxosCopy copy;
  final Widget? details;
  final VoidCallback onBack;
  final VoidCallback? onBoard;
  final VoidCallback onOpenFilters;
  final ValueChanged<String> onOpen;

  const ArkVtxosPage({
    super.key,
    required this.data,
    required this.copy,
    required this.details,
    required this.onBack,
    required this.onBoard,
    required this.onOpenFilters,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(child: details ?? _listView(context)),
    );
  }

  List<Widget> _warning(BuildContext context) => [
    if (data.warning case final message?) ...[
      BullText(
        message,
        role: BullTextRole.label,
        color: context.bull.textMuted,
      ),
      const Gap(BullSpacing.sm),
    ],
  ];

  Widget _summary(BuildContext context, ArkVtxoSummaryData summary) {
    final detail = summary.detail;
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BullText(summary.total, role: BullTextRole.display),
          const Gap(BullSpacing.xxs),
          BullText(
            detail == null
                ? copy.vtxosTotalInArk
                : '${copy.vtxosTotalInArk} · $detail',
            role: BullTextRole.body,
            color: context.bull.textMuted,
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, ArkVtxoRowData row) {
    final color = switch (row.tone) {
      ArkVtxoTone.expired => context.bull.error,
      ArkVtxoTone.expiring => context.bull.warning,
      _ => context.bull.textMuted,
    };
    final dot = row.tone == ArkVtxoTone.normal ? null : color;
    return Semantics(
      button: true,
      label: row.semantics,
      onTap: () => onOpen(row.id),
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('vtxo-details-${row.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onOpen(row.id),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BullText(
                        row.amount,
                        role: BullTextRole.body,
                        fontWeight: FontWeight.w600,
                      ),
                      const Gap(BullSpacing.xxs),
                      Row(
                        children: [
                          if (dot != null) ...[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: dot,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const Gap(BullSpacing.xs),
                          ],
                          Flexible(
                            child: BullText(
                              row.status,
                              role: BullTextRole.caption,
                              color: color,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                BullIcon(BullIcons.chevronRight, color: context.bull.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final values = data.rows;
    if (values.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.md,
          vertical: BullSpacing.xl,
        ),
        child: BullText(
          data.noneLabel,
          role: BullTextRole.body,
          textAlign: TextAlign.center,
          color: context.bull.textMuted,
        ),
      );
    }
    return Column(
      children: [
        for (final (index, vtxo) in values.indexed) ...[
          if (index > 0)
            Container(height: 1, color: context.bull.outlineVariant),
          _row(context, vtxo),
        ],
      ],
    );
  }

  Widget _empty(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: BullSpacing.xl,
      vertical: BullSpacing.xxl,
    ),
    child: Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: context.bull.surfaceContainer,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: BullIcon(
              BullIcons.accountBalanceWallet,
              size: 28,
              color: context.bull.textMuted,
            ),
          ),
        ),
        const Gap(BullSpacing.sm),
        Semantics(
          header: true,
          child: BullText(
            data.emptyLabel ?? data.noneLabel,
            role: BullTextRole.subtitle,
            fontWeight: FontWeight.w600,
            textAlign: TextAlign.center,
          ),
        ),
        const Gap(BullSpacing.xs),
        BullText(
          copy.vtxosEmptyBody,
          role: BullTextRole.body,
          textAlign: TextAlign.center,
          color: context.bull.textMuted,
        ),
        if (onBoard case final board?) ...[
          const Gap(BullSpacing.lg),
          BullButton.secondary(
            label: copy.vtxosBoardToArk,
            onPressed: board,
            size: BullButtonSize.small,
            compact: true,
          ),
        ],
      ],
    ),
  );

  Widget _listView(BuildContext context) {
    final showFilter = data.filters.isNotEmpty;
    final hasActiveFilter =
        showFilter && data.filters.any((f) => f.selected && f.index != 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTopBar(
          title: copy.vtxos,
          onBack: onBack,
          onAction: showFilter ? onOpenFilters : null,
          actionIcon: showFilter ? BullIcons.tune : null,
          actionTooltip: showFilter ? copy.filterTooltip : null,
          actionBadge: hasActiveFilter,
        ),
        if (data.emptyLabel != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.xxs,
              BullSpacing.page,
              BullSpacing.zero,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [..._warning(context)],
            ),
          ),
          // The empty state sits in the middle of the space left under the
          // filters, and still scrolls when that space is too small.
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(child: _empty(context)),
                ),
              ),
            ),
          ),
        ] else
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.xxs,
                BullSpacing.page,
                BullSpacing.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._warning(context),
                  if (data.summary case final summary?) ...[
                    _summary(context, summary),
                    const Gap(BullSpacing.md),
                    _list(context),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

final class ArkVtxoFilterData {
  final int index;
  final String label;
  final bool selected;

  const ArkVtxoFilterData({
    required this.index,
    required this.label,
    required this.selected,
  });
}

final class ArkVtxoSummaryData {
  final String total;
  final String? detail;

  const ArkVtxoSummaryData({required this.total, required this.detail});
}

final class ArkVtxoRowData {
  final String id;
  final String amount;
  final String status;
  final String semantics;
  final ArkVtxoTone tone;

  const ArkVtxoRowData({
    required this.id,
    required this.amount,
    required this.status,
    required this.semantics,
    required this.tone,
  });
}

enum ArkVtxoTone { normal, expiring, expired, locked }

/// Shared filter sheet for the VTXOs inventory, used by both the feature view
/// and the atlas frame.
class ArkVtxosFilterSheet extends StatelessWidget {
  final String title;
  final List<ArkVtxoFilterData> filters;
  final ValueChanged<int> onSelected;

  const ArkVtxosFilterSheet({
    super.key,
    required this.title,
    required this.filters,
    required this.onSelected,
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<ArkVtxoFilterData> filters,
    required ValueChanged<int> onSelected,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: ArkVtxosFilterSheet(
      title: title,
      filters: filters,
      onSelected: onSelected,
    ),
  );

  @override
  Widget build(BuildContext context) {
    void select(int index) {
      onSelected(index);
      Navigator.pop(context);
    }

    return BullSheetContent(
      title: title,
      body: BullListGroup(
        children: [
          for (final filter in filters)
            Semantics(
              container: true,
              excludeSemantics: true,
              label: filter.label,
              button: true,
              enabled: true,
              focusable: true,
              selected: filter.selected,
              inMutuallyExclusiveGroup: true,
              onTap: () => select(filter.index),
              child: BullListRow(
                title: filter.label,
                showChevron: false,
                onTap: () => select(filter.index),
                trailing: filter.selected
                    ? const BullIcon(BullIcons.check, size: 20)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}
