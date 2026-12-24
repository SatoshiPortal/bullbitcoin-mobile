import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/ark_localizations.dart';
import 'ark_amount_text.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

/// Mainnet target spacing; the estimates it feeds are always shown with `~`.
const _blocksPerHour = 6;
const _blocksPerDay = 144;

enum ArkVtxoFilterKind { all, active, expiring, expired, locked }

enum ArkVtxoStateKind {
  spendable,
  locked,
  spent,
  exited,
  unknown,
  abandonedBoard,
}

enum ArkVtxoWarningKind { stale, recovery, incomplete }

String arkVtxoAboutBlocks(ArkLocalizations loc, int blocks) =>
    blocks < _blocksPerDay
    ? loc.vtxosAboutHours(
        (blocks / _blocksPerHour).round().clamp(1, _blocksPerDay),
      )
    : loc.vtxosAboutDays((blocks / _blocksPerDay).round());

String arkVtxoStateLabel(ArkLocalizations loc, ArkVtxoStateKind state) =>
    switch (state) {
      ArkVtxoStateKind.spendable => loc.arkSpendableState,
      ArkVtxoStateKind.locked => loc.arkLockedState,
      ArkVtxoStateKind.spent => loc.arkSpentState,
      ArkVtxoStateKind.exited => loc.arkExitedState,
      ArkVtxoStateKind.unknown => loc.arkUnknownState,
      ArkVtxoStateKind.abandonedBoard => loc.arkAbandonedBoardState,
    };

String? arkVtxoWarningLabel(
  ArkLocalizations loc,
  ArkVtxoWarningKind? warning,
) => switch (warning) {
  ArkVtxoWarningKind.stale => loc.arkStale,
  ArkVtxoWarningKind.recovery => loc.arkRecovery,
  ArkVtxoWarningKind.incomplete => loc.arkVtxosIncomplete,
  null => null,
};

final class ArkVtxosData {
  final bool hidden;
  final ArkVtxoWarningKind? warning;
  final bool isEmpty;
  final ArkVtxoFilterKind activeFilter;
  final List<ArkVtxoFilterData> filters;
  final ArkVtxoSummaryData? summary;
  final List<ArkVtxoRowData> rows;

  const ArkVtxosData({
    required this.hidden,
    required this.warning,
    required this.isEmpty,
    required this.activeFilter,
    required this.filters,
    required this.summary,
    required this.rows,
  });
}

class ArkVtxosPage extends StatelessWidget {
  final ArkVtxosData data;
  final Widget? details;
  final VoidCallback onBack;
  final VoidCallback? onBoard;
  final VoidCallback onOpenFilters;
  final ValueChanged<String> onOpen;

  const ArkVtxosPage({
    super.key,
    required this.data,
    required this.details,
    required this.onBack,
    required this.onBoard,
    required this.onOpenFilters,
    required this.onOpen,
  });

  String _noneLabel(ArkLocalizations loc) => switch (data.activeFilter) {
    ArkVtxoFilterKind.all => loc.arkVtxosNoneAll,
    ArkVtxoFilterKind.active => loc.arkVtxosNoneActive,
    ArkVtxoFilterKind.expiring => loc.arkVtxosNoneExpiring,
    ArkVtxoFilterKind.expired => loc.arkVtxosNoneExpired,
    ArkVtxoFilterKind.locked => loc.arkVtxosNoneLocked,
  };

  String _rowStatus(ArkLocalizations loc, ArkVtxoRowData row) {
    final blocks = row.blocksLeft;
    return switch (row.tone) {
      ArkVtxoTone.locked => loc.arkVtxosLocked,
      ArkVtxoTone.expired => loc.arkVtxosExpired,
      ArkVtxoTone.expiring when blocks != null => loc.arkVtxosExpiringIn(
        arkVtxoAboutBlocks(loc, blocks),
      ),
      ArkVtxoTone.normal when blocks != null => loc.arkVtxosExpiresIn(
        arkVtxoAboutBlocks(loc, blocks),
      ),
      _ => arkVtxoStateLabel(loc, row.state),
    };
  }

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(child: details ?? _listView(context)),
    );
  }

  List<Widget> _warning(BuildContext context, ArkLocalizations loc) => [
    if (arkVtxoWarningLabel(loc, data.warning) case final message?) ...[
      BullText(
        message,
        role: BullTextRole.label,
        color: context.bull.textMuted,
      ),
      const Gap(BullSpacing.sm),
    ],
  ];

  Widget _summary(
    BuildContext context,
    ArkLocalizations loc,
    ArkVtxoSummaryData summary,
  ) {
    final detail = switch ((summary.liveCount, summary.nextExpiryBlocks)) {
      (final count?, final next?) => loc.vtxosCountNextExpiry(
        count,
        arkVtxoAboutBlocks(loc, next),
      ),
      (final count?, null) => loc.vtxosCount(count),
      (null, _) => null,
    };
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BullText(
            arkObservedSatsText(
              context,
              summary.totalSats,
              hidden: data.hidden,
            ),
            role: BullTextRole.display,
          ),
          const Gap(BullSpacing.xxs),
          BullText(
            detail == null
                ? loc.arkVtxosTotalInArk
                : '${loc.arkVtxosTotalInArk} · $detail',
            role: BullTextRole.body,
            color: context.bull.textMuted,
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, ArkLocalizations loc, ArkVtxoRowData row) {
    final color = switch (row.tone) {
      ArkVtxoTone.expired => context.bull.error,
      ArkVtxoTone.expiring => context.bull.warning,
      _ => context.bull.textMuted,
    };
    final dot = switch (row.tone) {
      ArkVtxoTone.normal || ArkVtxoTone.other => null,
      _ => color,
    };
    final status = _rowStatus(loc, row);
    final amount = arkObservedSatsText(context, row.sats, hidden: data.hidden);
    final semantics = loc.arkVtxosRowSemantics(amount, status);
    return Semantics(
      button: true,
      label: semantics,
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
                        amount,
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
                              status,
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

  Widget _list(BuildContext context, ArkLocalizations loc) {
    final values = data.rows;
    if (values.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.md,
          vertical: BullSpacing.xl,
        ),
        child: BullText(
          _noneLabel(loc),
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
          _row(context, loc, vtxo),
        ],
      ],
    );
  }

  Widget _empty(BuildContext context, ArkLocalizations loc) => Padding(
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
            data.activeFilter == ArkVtxoFilterKind.all
                ? loc.arkVtxosEmptyAll
                : _noneLabel(loc),
            role: BullTextRole.subtitle,
            fontWeight: FontWeight.w600,
            textAlign: TextAlign.center,
          ),
        ),
        const Gap(BullSpacing.xs),
        BullText(
          loc.arkVtxosEmptyBody,
          role: BullTextRole.body,
          textAlign: TextAlign.center,
          color: context.bull.textMuted,
        ),
        if (onBoard case final board?) ...[
          const Gap(BullSpacing.lg),
          BullButton.secondary(
            label: loc.arkVtxosBoardToArk,
            onPressed: board,
            size: BullButtonSize.small,
            compact: true,
          ),
        ],
      ],
    ),
  );

  Widget _listView(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final showFilter = data.filters.isNotEmpty;
    final hasActiveFilter =
        showFilter &&
        data.filters.any((f) => f.selected && f.kind != ArkVtxoFilterKind.all);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTopBar(
          title: loc.arkVtxos,
          onBack: onBack,
          onAction: showFilter ? onOpenFilters : null,
          actionIcon: showFilter ? BullIcons.tune : null,
          actionTooltip: showFilter ? loc.arkVtxosFilter : null,
          actionBadge: hasActiveFilter,
        ),
        if (data.isEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.xxs,
              BullSpacing.page,
              BullSpacing.zero,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [..._warning(context, loc)],
            ),
          ),
          // The empty state sits in the middle of the space left under the
          // filters, and still scrolls when that space is too small.
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(child: _empty(context, loc)),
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
                  ..._warning(context, loc),
                  if (data.summary case final summary?) ...[
                    _summary(context, loc, summary),
                    const Gap(BullSpacing.md),
                    _list(context, loc),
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
  final ArkVtxoFilterKind kind;
  final int count;
  final bool selected;

  const ArkVtxoFilterData({
    required this.kind,
    required this.count,
    required this.selected,
  });
}

final class ArkVtxoSummaryData {
  final BigInt? totalSats;
  final int? liveCount;
  final int? nextExpiryBlocks;

  const ArkVtxoSummaryData({
    required this.totalSats,
    required this.liveCount,
    required this.nextExpiryBlocks,
  });
}

final class ArkVtxoRowData {
  final String id;
  final BigInt sats;
  final ArkVtxoTone tone;
  final int? blocksLeft;
  final ArkVtxoStateKind state;

  const ArkVtxoRowData({
    required this.id,
    required this.sats,
    required this.tone,
    required this.blocksLeft,
    required this.state,
  });
}

/// How a row is drawn: [other] is a VTXO whose state, not its expiry, is shown.
enum ArkVtxoTone { normal, expiring, expired, locked, other }

String _vtxoFilterLabel(ArkLocalizations loc, ArkVtxoFilterData filter) =>
    loc.arkVtxosFilterCount(switch (filter.kind) {
      ArkVtxoFilterKind.all => loc.arkVtxoAll,
      ArkVtxoFilterKind.active => loc.arkVtxosFilterActive,
      ArkVtxoFilterKind.expiring => loc.arkVtxosFilterExpiring,
      ArkVtxoFilterKind.expired => loc.arkVtxoExpired,
      ArkVtxoFilterKind.locked => loc.arkVtxosFilterLocked,
    }, filter.count);

/// Shared filter sheet for the VTXOs inventory, used by both the feature view
/// and the atlas frame.
/// [onSelected] receives the [ArkVtxoFilterKind.index] of the chosen filter.
class ArkVtxosFilterSheet extends StatelessWidget {
  final List<ArkVtxoFilterData> filters;
  final ValueChanged<int> onSelected;

  const ArkVtxosFilterSheet({
    super.key,
    required this.filters,
    required this.onSelected,
  });

  static Future<void> show(
    BuildContext context, {
    required List<ArkVtxoFilterData> filters,
    required ValueChanged<int> onSelected,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: ArkVtxosFilterSheet(filters: filters, onSelected: onSelected),
  );

  @override
  Widget build(BuildContext context) {
    void select(int index) {
      onSelected(index);
      Navigator.pop(context);
    }

    final loc = arkLocalizationsOf(context);
    return BullSheetContent(
      title: loc.arkVtxosFilter,
      body: BullListGroup(
        children: [
          for (final filter in filters)
            Semantics(
              container: true,
              excludeSemantics: true,
              label: _vtxoFilterLabel(loc, filter),
              button: true,
              enabled: true,
              focusable: true,
              selected: filter.selected,
              inMutuallyExclusiveGroup: true,
              onTap: () => select(filter.kind.index),
              child: BullListRow(
                title: _vtxoFilterLabel(loc, filter),
                showChevron: false,
                onTap: () => select(filter.kind.index),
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
