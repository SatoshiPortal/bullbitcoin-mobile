import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

import '../generated/l10n/swap_localizations.dart';
import 'swap_date_format.dart';

enum SwapRestoreKind { lightningSend, lightningReceive, crossChain }

class SwapRestoreRowData {
  final SwapRestoreKind kind;
  final String shortId;
  final int amountSat;
  final DateTime date;
  final VoidCallback? onRescue;

  const SwapRestoreRowData({
    required this.kind,
    required this.shortId,
    required this.amountSat,
    required this.date,
    this.onRescue,
  });
}

class SwapRestorePage extends StatelessWidget {
  final VoidCallback onBack;
  final bool loading;
  final String? error;
  final int actionableCount;
  final List<SwapRestoreRowData> recoverable;
  final List<SwapRestoreRowData> others;

  const SwapRestorePage({
    super.key,
    required this.onBack,
    this.loading = false,
    this.error,
    required this.actionableCount,
    this.recoverable = const [],
    this.others = const [],
  });

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    return BullScaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            BullTopBar(title: copy.swapRestoreTitle, onBack: onBack),
            Expanded(child: _body(context, copy)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, SwapLocalizations copy) {
    if (loading) {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: 4,
        itemBuilder: (_, _) => const BullShimmerLine(height: 44),
      );
    }
    if (error case final message?) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: BullText(
            message,
            style: context.bullType.body,
            color: context.bull.textMuted,
            textAlign: .center,
          ),
        ),
      );
    }
    if (recoverable.isEmpty && others.isEmpty) {
      return Center(
        child: BullText(
          copy.swapRestoreNoSwaps,
          style: context.bullType.body,
          color: context.bull.textMuted,
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: BullText(
            copy.swapRestoreActionable(actionableCount),
            style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
            color: context.bull.textMuted,
          ),
        ),
        if (recoverable.isNotEmpty) ...[
          _section(context, copy.swapRestoreRecoverableSection),
          for (final row in recoverable) _SwapRow(row),
        ],
        if (others.isNotEmpty) ...[
          if (recoverable.isNotEmpty)
            _section(context, copy.swapRestoreAllSection),
          for (final row in others) _SwapRow(row),
        ],
      ],
    );
  }

  Widget _section(BuildContext context, String label) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: BullText(
        label.toUpperCase(),
        style: context.bullType.caption,
        color: context.bull.textMuted,
      ),
    ),
  );
}

class _SwapRow extends StatelessWidget {
  final SwapRestoreRowData data;

  const _SwapRow(this.data);

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    final open = data.onRescue;
    final kindLabel = switch (data.kind) {
      SwapRestoreKind.lightningSend => copy.swapRestoreKindLightningSend,
      SwapRestoreKind.lightningReceive => copy.swapRestoreKindLightningReceive,
      SwapRestoreKind.crossChain => copy.swapRestoreKindCrossChain,
    };
    final day = swapLocalDate(data.date);
    final preferences = BullAmountScope.maybeOf(context)?.snapshot;
    final amountText =
        preferences == null || !preferences.isReady || preferences.hideAmounts
        ? BullUiLocalizations.of(context).amountHidden
        : FormatAmount.sats(data.amountSat);
    final detail = data.amountSat > 0 ? '$amountText · $day' : day;
    final completedLabel = copy.coreSwapsStatusCompleted;
    final name = [
      kindLabel,
      data.shortId,
      detail,
      if (open == null) completedLabel,
    ].join(', ');
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                BullText(
                  kindLabel,
                  style: context.bullType.body,
                  color: context.bull.text,
                ),
                BullText(
                  data.shortId,
                  style: context.bullType.caption,
                  color: context.bull.textMuted,
                ),
                const Gap(2),
                BullText(
                  detail,
                  style: context.bullType.caption,
                  color: context.bull.textMuted,
                ),
              ],
            ),
          ),
          const Gap(8),
          if (open == null)
            BullBadge(
              label: completedLabel,
              background: context.bull.success.withValues(alpha: 0.15),
              foreground: context.bull.success,
            )
          else
            BullIcon(
              BullIcons.chevronRight,
              color: context.bull.textMuted,
              size: 22,
            ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: open != null ? true : null,
      label: name,
      onTap: open,
      child: ExcludeSemantics(
        child: open == null
            ? row
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: row,
              ),
      ),
    );
  }
}
