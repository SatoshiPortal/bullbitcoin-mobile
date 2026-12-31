import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/ark_localizations.dart';
import 'ark_amount_text.dart';
import 'ark_fiat.dart';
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
  final Future<void> Function() onRefresh;

  const ArkVtxosPage({
    super.key,
    required this.data,
    required this.details,
    required this.onBack,
    required this.onBoard,
    required this.onOpenFilters,
    required this.onOpen,
    required this.onRefresh,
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

  Widget _fiat(BuildContext context, ArkFiat fiat) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(
      fiat.text(context),
      style: context.bullType.caption.copyWith(
        color: context.bull.textMuted,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
  );

  /// The two-stat bar of the app's Coins list: what is held, and what is next.
  Widget _summary(
    BuildContext context,
    ArkLocalizations loc,
    ArkVtxoSummaryData summary,
  ) {
    final colors = context.bull;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: BullSpacing.md,
        vertical: BullSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BullStatTile(
                  label: switch (summary.liveCount) {
                    final count? => loc.vtxosCount(count),
                    null => loc.arkVtxos,
                  },
                  value: arkObservedSatsText(
                    context,
                    summary.totalSats,
                    hidden: data.hidden,
                  ),
                ),
                if (summary.fiat case final fiat?) _fiat(context, fiat),
              ],
            ),
          ),
          Container(
            width: 1,
            height: 36,
            margin: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
            color: colors.outlineVariant,
          ),
          Expanded(
            child: BullStatTile(
              label: loc.arkVtxosNextExpiry,
              value: switch (summary.nextExpiryBlocks) {
                final blocks? => arkVtxoAboutBlocks(loc, blocks),
                null => '—',
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, ArkLocalizations loc, ArkVtxoRowData row) {
    final colors = context.bull;
    final (icon, iconColor, textColor) = switch (row.tone) {
      ArkVtxoTone.normal => (
        BullIcons.checkCircle,
        colors.success,
        colors.textMuted,
      ),
      ArkVtxoTone.expiring => (
        BullIcons.schedule,
        colors.warning,
        colors.warning,
      ),
      ArkVtxoTone.expired => (
        BullIcons.errorOutline,
        colors.error,
        colors.error,
      ),
      ArkVtxoTone.locked => (
        BullIcons.lock,
        colors.textMuted,
        colors.textMuted,
      ),
      ArkVtxoTone.other => (null, null, colors.textMuted),
    };
    final status = _rowStatus(loc, row);
    final amount = arkObservedSatsText(context, row.sats, hidden: data.hidden);
    return Semantics(
      button: true,
      label: loc.arkVtxosRowSemantics(amount, status),
      onTap: () => onOpen(row.id),
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('vtxo-details-${row.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onOpen(row.id),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: colors.outlineVariant)),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: BullSpacing.md,
            vertical: BullSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      amount,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.text,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (row.fiat case final fiat?) _fiat(context, fiat),
                    const Gap(BullSpacing.xxs),
                    Row(
                      children: [
                        if (icon != null) ...[
                          BullIcon(icon, size: 13, color: iconColor),
                          const Gap(BullSpacing.xxs),
                        ],
                        Flexible(
                          child: BullText(
                            status,
                            role: BullTextRole.caption,
                            color: textColor,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              BullIcon(BullIcons.chevronRight, color: colors.textMuted),
            ],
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
      children: [for (final vtxo in values) _row(context, loc, vtxo)],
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
          trailing: showFilter
              ? BullFilterButton(
                  active: hasActiveFilter,
                  onPressed: onOpenFilters,
                )
              : null,
        ),
        if (data.summary case final summary? when !data.isEmpty)
          _summary(context, loc, summary),
        Expanded(
          child: BullRefreshIndicator(
            onRefresh: onRefresh,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    // The empty state sits in the middle of the space left.
                    mainAxisAlignment: data.isEmpty
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    children: [
                      if (arkVtxoWarningLabel(loc, data.warning)
                          case final message?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            BullSpacing.md,
                            BullSpacing.sm,
                            BullSpacing.md,
                            BullSpacing.zero,
                          ),
                          child: BullText(
                            message,
                            role: BullTextRole.label,
                            color: context.bull.textMuted,
                          ),
                        ),
                      if (data.isEmpty)
                        _empty(context, loc)
                      else if (data.summary != null)
                        _list(context, loc),
                    ],
                  ),
                ),
              ),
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
  final ArkFiat? fiat;

  const ArkVtxoSummaryData({
    required this.totalSats,
    required this.liveCount,
    required this.nextExpiryBlocks,
    this.fiat,
  });
}

final class ArkVtxoRowData {
  final String id;
  final BigInt sats;
  final ArkVtxoTone tone;
  final int? blocksLeft;
  final ArkVtxoStateKind state;
  final ArkFiat? fiat;

  const ArkVtxoRowData({
    required this.id,
    required this.sats,
    required this.tone,
    required this.blocksLeft,
    required this.state,
    this.fiat,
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
abstract final class ArkVtxosFilterSheet {
  static Future<void> show(
    BuildContext context, {
    required List<ArkVtxoFilterData> filters,
    required ValueChanged<int> onSelected,
  }) {
    final loc = arkLocalizationsOf(context);
    return BullFilterSheet.show<ArkVtxoFilterKind>(
      context: context,
      selection:
          filters.where((filter) => filter.selected).firstOrNull?.kind ??
          ArkVtxoFilterKind.all,
      isActive: (kind) => kind != ArkVtxoFilterKind.all,
      clear: (_) => ArkVtxoFilterKind.all,
      onChanged: (kind) => onSelected(kind.index),
      groups: (selected, select) => [
        BullFilterGroup<ArkVtxoFilterKind>.single(
          selected: selected,
          options: {
            for (final filter in filters)
              filter.kind: _vtxoFilterLabel(loc, filter),
          },
          onChanged: select,
        ),
      ],
    );
  }
}
