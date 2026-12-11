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

  const ArkVtxosCopy({
    required this.vtxosTotalInArk,
    required this.vtxosEmptyBody,
    required this.vtxosBoardToArk,
    required this.vtxos,
  });
}

class ArkVtxosPage extends StatelessWidget {
  final ArkVtxosData data;
  final ArkVtxosCopy copy;
  final Widget? details;
  final VoidCallback onBack;
  final VoidCallback? onBoard;
  final ValueChanged<int> onFilter;
  final ValueChanged<String> onOpen;

  const ArkVtxosPage({
    super.key,
    required this.data,
    required this.copy,
    required this.details,
    required this.onBack,
    required this.onBoard,
    required this.onFilter,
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
  Widget _filters() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final filter in data.filters)
          Padding(
            padding: const EdgeInsets.only(right: BullSpacing.xs),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(
                heightFactor: 1,
                child: _FilterChip(
                  label: filter.label,
                  selected: filter.selected,
                  onTap: () => onFilter(filter.index),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _summary(BuildContext context, ArkVtxoSummaryData summary) {
    return Container(
      padding: const EdgeInsets.all(BullSpacing.lg),
      decoration: BoxDecoration(
        color: context.bull.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BullText(
              copy.vtxosTotalInArk,
              role: BullTextRole.label,
              color: context.bull.textMuted,
            ),
            const Gap(BullSpacing.xxs),
            BullText(
              summary.total,
              role: BullTextRole.headline,
              fontWeight: FontWeight.w700,
            ),
            if (summary.detail case final detail?) ...[
              const Gap(BullSpacing.xxs),
              BullText(
                detail,
                role: BullTextRole.label,
                color: context.bull.textMuted,
              ),
            ],
          ],
        ),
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
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.md,
              BullSpacing.sm,
              BullSpacing.sm,
              BullSpacing.sm,
            ),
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
    return Container(
      decoration: BoxDecoration(
        color: context.bull.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Column(
        children: [
          for (final (index, vtxo) in values.indexed) ...[
            if (index > 0)
              Container(height: 1, color: context.bull.outlineVariant),
            _row(context, vtxo),
          ],
        ],
      ),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTopBar(title: copy.vtxos, onBack: onBack),
        if (data.emptyLabel != null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.md,
              BullSpacing.xxs,
              BullSpacing.md,
              BullSpacing.zero,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [..._warning(context), _filters()],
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
                BullSpacing.md,
                BullSpacing.xxs,
                BullSpacing.md,
                BullSpacing.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ..._warning(context),
                  if (data.summary case final summary?) ...[
                    _summary(context, summary),
                    const Gap(BullSpacing.xs),
                    _filters(),
                    const Gap(BullSpacing.xs),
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

/// A filter as the Coins sort and filter sheet draws its options: square
/// corners, and a light red fill with a red border once selected.
class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        // The whole row height is the tap target, not only the drawn chip.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Center(heightFactor: 1, child: _chip(context, colors)),
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, BullTheme colors) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(
      color: selected ? colors.primary.withValues(alpha: 0.08) : colors.surface,
      borderRadius: BorderRadius.circular(context.bullShapes.button),
      border: Border.all(
        color: selected ? colors.primary : colors.outlineVariant,
        width: selected ? 1.5 : 1,
      ),
    ),
    child: Text(
      label,
      style: context.bullType.caption.copyWith(
        color: selected ? colors.primary : colors.text,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
    ),
  );
}
