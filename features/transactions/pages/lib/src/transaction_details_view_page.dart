import '../generated/l10n/transactions_localizations.dart'
    show TransactionsLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import 'pending_transaction_page.dart'
    show TransactionPaymentStatus, TransactionPaymentStatusData;

typedef TransactionDetailsAction = ({String label, VoidCallback? onPressed});

typedef TransactionDetailsHeroData = ({
  String magnitude,
  String? unit,
  BullAmountSign sign,
  bool muted,
  String? fiat,
  String? status,
  BullStatusTone statusTone,
  String? unitTooltip,
  VoidCallback? onToggleUnit,
});

TransactionDetailsHeroData transactionDetailsBitcoinHero(
  BuildContext context, {
  required int sats,
  required BitcoinUnit unit,
  required BullAmountSign sign,
  required bool muted,
  required String? fiat,
  required String? status,
  required BullStatusTone statusTone,
  required VoidCallback? onToggleUnit,
}) {
  final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
  final hidden = snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
  return (
    magnitude: hidden
        ? TransactionsLocalizations.of(context).amountHidden
        : bullSatsMagnitude(sats, unit, bullDateLocale(context)),
    unit: unit.code.toUpperCase(),
    sign: hidden ? BullAmountSign.none : sign,
    muted: muted,
    fiat: hidden ? null : fiat,
    status: status,
    statusTone: statusTone,
    unitTooltip: unit == BitcoinUnit.btc
        ? BitcoinUnit.sats.code
        : BitcoinUnit.btc.code,
    onToggleUnit: onToggleUnit,
  );
}

sealed class TransactionDetailsRowItem {
  final String label;
  final bool wideLabel;

  const TransactionDetailsRowItem({
    required this.label,
    this.wideLabel = false,
  });
}

final class TransactionDetailsTextRow extends TransactionDetailsRowItem {
  final String value;
  final BullStatusTone? tone;
  final bool singleLine;

  const TransactionDetailsTextRow({
    required super.label,
    required this.value,
    this.tone,
    this.singleLine = false,
    super.wideLabel = false,
  });
}

final class TransactionDetailsIdentifierRow extends TransactionDetailsRowItem {
  final String value;
  final String copyLabel;
  final String copiedMessage;
  final bool transactionId;
  final String? shareLabel;
  final VoidCallback? onShare;
  final String? explorerLabel;
  final VoidCallback? onExplorer;

  const TransactionDetailsIdentifierRow({
    required super.label,
    required this.value,
    required this.copyLabel,
    required this.copiedMessage,
    required this.transactionId,
    super.wideLabel,
    this.shareLabel,
    this.onShare,
    this.explorerLabel,
    this.onExplorer,
  });

  Widget _link(BuildContext context) {
    final short = bullShortIdentifier(value);
    return BullTextLink(
      text: short,
      textAlign: TextAlign.end,
      semanticsLabel: '$label: $short',
      copyValue: value,
      copiedMessage: copiedMessage,
      onLongPressHint: copyLabel,
      onTap: () => BullIdentifierSheet.show(
        context,
        title: label,
        value: value,
        copyLabel: copyLabel,
        copiedMessage: copiedMessage,
        splitTransactionId: transactionId,
        shareLabel: shareLabel,
        onShare: onShare,
        explorerLabel: explorerLabel,
        onExplorer: onExplorer,
      ),
    );
  }
}

final class TransactionDetailsCopyRow extends TransactionDetailsRowItem {
  final String value;
  final String copiedMessage;
  final bool shorten;

  const TransactionDetailsCopyRow({
    required super.label,
    required this.value,
    required this.copiedMessage,
    this.shorten = true,
  });

  Widget _copy() {
    final text = shorten ? bullShortIdentifier(value) : value;
    return BullCopyValue(
      value: value,
      text: text,
      semanticsLabel: '$label: $text',
      textAlign: TextAlign.end,
      copiedMessage: copiedMessage,
    );
  }
}

typedef TransactionDetailsFeeLine = ({String label, String value});

final class TransactionDetailsFeeRow extends TransactionDetailsRowItem {
  final String title;
  final List<TransactionDetailsFeeLine> fees;
  final TransactionDetailsFeeLine total;
  final List<TransactionDetailsFeeLine> afterTotal;
  final String explanation;

  const TransactionDetailsFeeRow({
    required super.label,
    required this.title,
    required this.fees,
    required this.total,
    required this.afterTotal,
    required this.explanation,
  });

  Widget _link(BuildContext context) => BullTextLink(
    text: total.value,
    semanticsLabel: '$label: ${total.value}',
    textAlign: TextAlign.end,
    onTap: () => BullBottomSheet.show<void>(
      context: context,
      child: BullFeeSheet(
        title: title,
        rows: [
          for (final row in fees)
            BullFeeLine(label: row.label, value: row.value),
        ],
        total: BullFeeLine(label: total.label, value: total.value),
        afterTotal: [
          for (final row in afterTotal)
            BullFeeLine(label: row.label, value: row.value),
        ],
        explanation: explanation,
      ),
    ),
  );
}

/// Shared row layout used by both app transaction details and atlas frames.
class TransactionDetailsViewRow extends StatelessWidget {
  final String label;
  final Widget value;
  final bool wideLabel;

  const TransactionDetailsViewRow({
    super.key,
    required this.label,
    required this.value,
    this.wideLabel = false,
  });

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.bull.border)),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.touchTarget),
      child: Row(
        children: [
          Flexible(
            flex: wideLabel ? 3 : 2,
            fit: FlexFit.tight,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.bullType.body.copyWith(
                  color: context.bull.textMuted,
                ),
              ),
            ),
          ),
          const Gap(BullSpacing.sm),
          Flexible(
            flex: wideLabel ? 2 : 3,
            fit: FlexFit.tight,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: value,
            ),
          ),
        ],
      ),
    ),
  );
}

class TransactionDetailsRowsList extends StatelessWidget {
  final List<TransactionDetailsRowItem> items;

  const TransactionDetailsRowsList({super.key, required this.items});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final item in items)
        switch (item) {
          TransactionDetailsTextRow(
            :final label,
            :final value,
            :final tone,
            :final singleLine,
            :final wideLabel,
          ) =>
            TransactionDetailsViewRow(
              label: label,
              wideLabel: wideLabel,
              value: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: singleLine ? 1 : null,
                overflow: singleLine ? TextOverflow.ellipsis : null,
                style: context.bullType.body.copyWith(
                  color: tone?.textColor(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          final TransactionDetailsIdentifierRow row =>
            TransactionDetailsViewRow(
              label: row.label,
              wideLabel: row.wideLabel,
              value: row._link(context),
            ),
          final TransactionDetailsCopyRow row => TransactionDetailsViewRow(
            label: row.label,
            value: row._copy(),
          ),
          final TransactionDetailsFeeRow row => TransactionDetailsViewRow(
            label: row.label,
            value: row._link(context),
          ),
        },
    ],
  );
}

/// Shared IndexedStack switcher between payment status and transaction details,
/// preserving scroll state and ticker mode across both app and atlas.
class TransactionDetailsStatusSwitcher extends StatelessWidget {
  final bool showingStatus;
  final bool awaitingInitialStatus;
  final String statusTitle;
  final String loadingLabel;
  final VoidCallback? onClose;
  final TransactionPaymentStatusData? statusData;
  final Widget? statusBottom;
  final TransactionDetailsAction? detailsAction;
  final Widget details;

  const TransactionDetailsStatusSwitcher({
    super.key,
    required this.showingStatus,
    required this.statusTitle,
    required this.loadingLabel,
    required this.details,
    this.awaitingInitialStatus = false,
    this.onClose,
    this.statusData,
    this.statusBottom,
    this.detailsAction,
  });

  @override
  Widget build(BuildContext context) {
    final showStatusTab = showingStatus || awaitingInitialStatus;
    return IndexedStack(
      sizing: StackFit.expand,
      index: showStatusTab ? 0 : 1,
      children: [
        TickerMode(
          enabled: showStatusTab,
          child: awaitingInitialStatus
              ? Scaffold(
                  body: SafeArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          // Same toolbar band as the resolved Status chrome:
                          // the Close control must not move when it loads.
                          height:
                              AppBarTheme.of(context).toolbarHeight ??
                              kToolbarHeight,
                          child: BullTopBar(
                            title: statusTitle,
                            onAction: onClose,
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: BullSpacing.page,
                            ),
                            child: BullStatusSkeleton(
                              loadingLabel: loadingLabel,
                              stepCount: 3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : switch (statusData) {
                  final data? => Column(
                    children: [
                      Expanded(
                        child: MediaQuery.removePadding(
                          context: context,
                          removeBottom: true,
                          child: TransactionPaymentStatus(
                            data: data,
                            onClose: onClose,
                            bottom: statusBottom,
                          ),
                        ),
                      ),
                      if (detailsAction case final action?)
                        BullActionBarSurface(
                          onScene: true,
                          child: BullActionStack(
                            primary: BullStackAction(
                              label: action.label,
                              onPressed: action.onPressed,
                            ),
                          ),
                        ),
                    ],
                  ),
                  null => const SizedBox.shrink(),
                },
        ),
        TickerMode(enabled: !showStatusTab, child: details),
      ],
    );
  }
}

/// Shared presentation shell for transaction details, orders, order swaps,
/// Payjoin sessions, and pending broadcasts.
class TransactionDetailsViewPage extends StatelessWidget {
  final String title;
  final VoidCallback? onClose;
  final bool fromHistory;
  final bool busy;
  final bool loading;
  final String loadingLabel;
  final String? errorMessage;
  final String? retryLabel;
  final VoidCallback? onRetry;
  final Future<void> Function() onRefresh;
  final TransactionDetailsHeroData? hero;
  final List<TransactionDetailsRowItem> rows;
  final List<Widget> extras;
  final List<TransactionDetailsAction> actions;

  const TransactionDetailsViewPage({
    super.key,
    required this.title,
    required this.onClose,
    required this.fromHistory,
    required this.onRefresh,
    this.busy = false,
    this.loading = false,
    this.loadingLabel = '',
    this.errorMessage,
    this.retryLabel,
    this.onRetry,
    this.hero,
    this.rows = const [],
    this.extras = const [],
    this.actions = const [],
  });

  static Future<String?> editNote(
    BuildContext context, {
    required String title,
    required String inputLabel,
    required String saveLabel,
    Future<Set<String>>? suggestionsFuture,
  }) => BullBottomSheet.show<String>(
    context: context,
    avoidKeyboard: true,
    child: Builder(
      builder: (sheetContext) => BullNoteSheet(
        title: title,
        inputLabel: inputLabel,
        saveLabel: saveLabel,
        suggestionsFuture: suggestionsFuture,
        onSave: (note) => Navigator.of(sheetContext).pop(note),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final heroWidget = switch (hero) {
      final data? => BullAmountHero(
        amount: data.magnitude,
        unit: data.unit,
        sign: data.sign,
        muted: data.muted,
        fiat: data.fiat,
        status: data.status,
        statusTone: data.statusTone,
        unitTooltip: data.unitTooltip,
        onUnitTap: data.onToggleUnit,
      ),
      null => null,
    };
    final progress = busy
        ? const PreferredSize(
            preferredSize: Size.fromHeight(
              BullFadingLinearProgress.defaultHeight,
            ),
            child: BullFadingLinearProgress(trigger: true, fadeIn: false),
          )
        : null;
    final scaffold = Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        forceMaterialTransparency: true,
        // A flexibleSpace spans the whole app bar, its bottom strip included,
        // so reserving that strip keeps the bar in the toolbar band and the
        // title on the same line as the Status chrome while a strip shows.
        flexibleSpace: Padding(
          padding: EdgeInsets.only(bottom: progress?.preferredSize.height ?? 0),
          child: TransactionDetailsTopBar(
            title: title,
            onClose: onClose,
            fromHistory: fromHistory,
          ),
        ),
        bottom: progress,
      ),
      body: SafeArea(
        bottom: actions.isEmpty,
        child: switch ((loading, errorMessage)) {
          (true, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
            child: BullDetailsSkeleton(loadingLabel: loadingLabel),
          ),
          (_, final error?) => Padding(
            padding: const EdgeInsets.all(BullSpacing.lg),
            child: Center(
              child: BullErrorState(
                message: error,
                retryLabel: retryLabel ?? '',
                onRetry: onRetry,
              ),
            ),
          ),
          _ => BullRefreshIndicator(
            onRefresh: onRefresh,
            fadeInProgress: false,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                BullSpacing.md,
                BullSpacing.page,
                BullSpacing.lg,
              ),
              children: [
                if (heroWidget != null) ...[
                  heroWidget,
                  const Gap(BullSpacing.lg),
                ],
                TransactionDetailsRowsList(items: rows),
                ...extras,
              ],
            ),
          ),
        },
      ),
      bottomNavigationBar: actions.isEmpty
          ? null
          : BullActionBarSurface(
              onScene: false,
              child: BullActionStack(
                primary: BullStackAction(
                  label: actions.first.label,
                  onPressed: actions.first.onPressed,
                ),
                secondary: [
                  for (final action in actions.skip(1))
                    BullStackAction(
                      label: action.label,
                      onPressed: action.onPressed,
                    ),
                ],
              ),
            ),
    );
    return BullRefreshIndicator.shareProgress(child: scaffold);
  }
}

class TransactionDetailsNotes extends StatelessWidget {
  final List<Widget> children;

  const TransactionDetailsNotes({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class TransactionDetailsNote extends StatelessWidget {
  final String note;
  final String label;
  final String deleteLabel;
  final VoidCallback onDelete;
  final String copiedMessage;
  final String copyLabel;

  const TransactionDetailsNote({
    super.key,
    required this.note,
    required this.label,
    required this.deleteLabel,
    required this.onDelete,
    required this.copiedMessage,
    required this.copyLabel,
  });

  @override
  Widget build(BuildContext context) => BullNoteRow(
    note: note,
    label: label,
    deleteLabel: deleteLabel,
    onDelete: onDelete,
    copiedMessage: copiedMessage,
    copyLabel: copyLabel,
  );
}

class TransactionDetailsNotice extends StatelessWidget {
  final String message;
  final BullNoticeTone tone;
  final Widget? action;

  const TransactionDetailsNotice({
    super.key,
    required this.message,
    required this.tone,
    this.action,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md),
    child: BullNotice(body: message, tinted: true, tone: tone, action: action),
  );
}

class TransactionDetailsTopBar extends StatelessWidget {
  final String title;
  final bool fromHistory;
  final VoidCallback? onClose;

  const TransactionDetailsTopBar({
    super.key,
    required this.title,
    required this.fromHistory,
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final close = onClose;
    return Stack(
      fit: StackFit.expand,
      children: [
        BullTopBar(
          title: title,
          onBack: fromHistory ? null : close,
          trailing: fromHistory && close != null
              ? const SizedBox.square(dimension: BullSizes.touchTarget)
              : null,
        ),
        if (fromHistory && close != null)
          PositionedDirectional(
            start: 8,
            bottom: 8,
            child: SizedBox.square(
              dimension: BullSizes.touchTarget,
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: close,
                color: context.bull.text,
                icon: const BullGlyph(BullGlyphShape.close),
              ),
            ),
          ),
      ],
    );
  }
}
