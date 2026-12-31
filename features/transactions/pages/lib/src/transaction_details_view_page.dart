import '../generated/l10n/transactions_localizations.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import 'pending_transaction_page.dart';
import 'transaction_date_format.dart';
import 'transaction_details_vocabulary.dart';

typedef TransactionDetailsAction = ({
  TransactionDetailsActionKind kind,
  VoidCallback? onPressed,
});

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

/// The hero of an amount in a fiat or exchange currency.
TransactionDetailsHeroData transactionDetailsCurrencyHero(
  BuildContext context, {
  required num amount,
  required String currency,
  required BullAmountSign sign,
  required bool muted,
  required String? status,
  required BullStatusTone statusTone,
}) {
  final snapshot = BullAmountScope.maybeOf(context)?.snapshot;
  final hidden = snapshot == null || !snapshot.isReady || snapshot.hideAmounts;
  return (
    magnitude: hidden
        ? TransactionsLocalizations.of(context).amountHidden
        : bullFiatAmount(context, amount, currency),
    unit: hidden ? currency : null,
    sign: hidden ? BullAmountSign.none : sign,
    muted: muted,
    fiat: null,
    status: status,
    statusTone: statusTone,
    unitTooltip: null,
    onToggleUnit: null,
  );
}

sealed class TransactionDetailsRowItem {
  final TransactionDetailsLabel label;

  const TransactionDetailsRowItem({required this.label});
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
  });
}

/// A row that shows an amount, hidden by the amount privacy setting.
final class TransactionDetailsAmountRow extends TransactionDetailsRowItem {
  final TransactionDetailsAmount amount;

  const TransactionDetailsAmountRow({
    required super.label,
    required this.amount,
  });
}

/// The row that shows when a transaction or order happened.
final class TransactionDetailsDateRow extends TransactionDetailsRowItem {
  final DateTime time;

  const TransactionDetailsDateRow({required this.time})
    : super(label: const TransactionDetailsLabel.kind(.date));
}

/// Shares the whole identifier, with the same failure feedback in every host.
Future<void> shareTransactionIdentifier(
  BuildContext context,
  String value, {
  BullShareIdentifier share = BullIdentifierShare.share,
}) async {
  if (await share(context, value) case Err() when context.mounted) {
    BullSnackBar.show(
      context,
      message: TransactionsLocalizations.of(context).transactionDetailLoadError,
    );
  }
}

final class TransactionDetailsIdentifierRow extends TransactionDetailsRowItem {
  final String value;
  final bool transactionId;
  final VoidCallback? onShare;
  final VoidCallback? onExplorer;

  const TransactionDetailsIdentifierRow({
    required super.label,
    required this.value,
    required this.transactionId,
    this.onShare,
    this.onExplorer,
  });

  Widget _link(BuildContext context, String label) {
    final loc = TransactionsLocalizations.of(context);
    final short = bullShortIdentifier(value);
    return BullTextLink(
      text: short,
      textAlign: TextAlign.end,
      semanticsLabel: '$label: $short',
      copyValue: value,
      copiedMessage: loc.copiedToClipboard,
      onLongPressHint: loc.txDetailsCopy,
      onTap: () => BullIdentifierSheet.show(
        context,
        title: label,
        value: value,
        copyLabel: loc.txDetailsCopy,
        copiedMessage: loc.copiedToClipboard,
        splitTransactionId: transactionId,
        shareLabel: onShare == null ? null : loc.txDetailsShare,
        onShare: onShare,
        explorerLabel: onExplorer == null ? null : loc.viewerViewInExplorer,
        onExplorer: onExplorer,
      ),
    );
  }
}

final class TransactionDetailsCopyRow extends TransactionDetailsRowItem {
  final String value;
  final bool shorten;

  const TransactionDetailsCopyRow({
    required super.label,
    required this.value,
    this.shorten = true,
  });

  Widget _copy(BuildContext context, String label) {
    final text = shorten ? bullShortIdentifier(value) : value;
    return BullCopyValue(
      value: value,
      text: text,
      semanticsLabel: '$label: $text',
      textAlign: TextAlign.end,
      copiedMessage: TransactionsLocalizations.of(context).copiedToClipboard,
    );
  }
}

/// A row whose value opens a page outside the app.
final class TransactionDetailsLinkRow extends TransactionDetailsRowItem {
  final String value;
  final VoidCallback onTap;

  const TransactionDetailsLinkRow({
    required super.label,
    required this.value,
    required this.onTap,
  });
}

typedef TransactionDetailsFeeLine = ({
  TransactionDetailsLabel label,
  TransactionDetailsAmount amount,
});

final class TransactionDetailsFeeRow extends TransactionDetailsRowItem {
  final List<TransactionDetailsFeeLine> fees;
  final bool estimate;
  final TransactionDetailsAmount total;
  final List<TransactionDetailsFeeLine> afterTotal;
  final TransactionDetailsFeeExplanation explanation;

  const TransactionDetailsFeeRow({
    required this.fees,
    required this.estimate,
    required this.total,
    required this.afterTotal,
    required this.explanation,
  }) : super(label: const TransactionDetailsLabel.kind(.fees));

  Widget _link(BuildContext context, String label) {
    final loc = TransactionsLocalizations.of(context);
    final totalValue = total.resolve(context);
    final totalFiat = total.resolveFiat(context);
    BullFeeLine line(TransactionDetailsFeeLine row) => BullFeeLine(
      label: row.label.resolve(context),
      value: row.amount.resolve(context),
      detail: row.amount.resolveFiat(context),
    );
    return BullTextLink(
      text: totalValue,
      semanticsLabel: '$label: $totalValue',
      textAlign: TextAlign.end,
      onTap: () => BullBottomSheet.show<void>(
        context: context,
        child: BullFeeSheet(
          title: loc.txDetailsFeeDetails,
          rows: [for (final row in fees) line(row)],
          total: BullFeeLine(
            label:
                (estimate
                        ? TransactionDetailsLabelKind.estimatedTotalFees
                        : TransactionDetailsLabelKind.totalFees)
                    .resolve(context),
            value: totalValue,
            detail: totalFiat,
          ),
          afterTotal: [for (final row in afterTotal) line(row)],
          explanation: explanation.resolve(context),
        ),
      ),
    );
  }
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
          ) =>
            TransactionDetailsViewRow(
              label: label.resolve(context),
              wideLabel: label.wide,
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
          TransactionDetailsAmountRow(:final label, :final amount) =>
            TransactionDetailsViewRow(
              label: label.resolve(context),
              wideLabel: label.wide,
              value: Text(
                amount.resolve(context),
                textAlign: TextAlign.end,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          TransactionDetailsDateRow(:final label, :final time) =>
            TransactionDetailsViewRow(
              label: label.resolve(context),
              value: Text(
                bullTransactionDateTime(context, time),
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          final TransactionDetailsIdentifierRow row =>
            TransactionDetailsViewRow(
              label: row.label.resolve(context),
              wideLabel: row.label.wide,
              value: row._link(context, row.label.resolve(context)),
            ),
          final TransactionDetailsCopyRow row => TransactionDetailsViewRow(
            label: row.label.resolve(context),
            wideLabel: row.label.wide,
            value: row._copy(context, row.label.resolve(context)),
          ),
          TransactionDetailsLinkRow(:final label, :final value, :final onTap) =>
            TransactionDetailsViewRow(
              label: label.resolve(context),
              wideLabel: label.wide,
              value: BullTextLink(
                text: value,
                textAlign: TextAlign.end,
                onTap: onTap,
              ),
            ),
          final TransactionDetailsFeeRow row => TransactionDetailsViewRow(
            label: row.label.resolve(context),
            wideLabel: row.label.wide,
            value: row._link(context, row.label.resolve(context)),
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
  final VoidCallback? onClose;
  final TransactionPaymentStatusData? statusData;
  final Widget? statusBottom;

  /// What the user can do about the payment itself, pinned above Details.
  final TransactionDetailsAction? statusAction;
  final VoidCallback onViewDetails;
  final Widget details;

  const TransactionDetailsStatusSwitcher({
    super.key,
    required this.showingStatus,
    required this.details,
    required this.onViewDetails,
    this.awaitingInitialStatus = false,
    this.onClose,
    this.statusData,
    this.statusBottom,
    this.statusAction,
  });

  @override
  Widget build(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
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
                            title: loc.txDetailsStatusTitle,
                            onAction: onClose,
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: BullSpacing.page,
                            ),
                            child: BullStatusSkeleton(
                              loadingLabel: loc.txDetailsLoading,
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
                            extraFooterHeight: statusAction == null
                                ? 0
                                : BullSizes.button + BullSpacing.xs,
                          ),
                        ),
                      ),
                      BullActionBarSurface(
                        onScene: true,
                        child: switch (statusAction) {
                          // What an unpaid order waits for is the page's main
                          // action: filled, above an outlined Details.
                          final action? when action.kind.leadsStatus =>
                            BullActionStack(
                              primary: BullStackAction(
                                label: action.kind.resolve(context),
                                onPressed: action.onPressed,
                              ),
                              secondary: [
                                BullStackAction(
                                  label: loc.paymentStatusViewDetails,
                                  onPressed: onViewDetails,
                                ),
                              ],
                            ),
                          final action => BullActionStack(
                            primaryLast: true,
                            primary: BullStackAction(
                              label: loc.paymentStatusViewDetails,
                              onPressed: onViewDetails,
                            ),
                            secondary: [
                              if (action != null)
                                BullStackAction(
                                  label: action.kind.resolve(context),
                                  onPressed: action.onPressed,
                                ),
                            ],
                          ),
                        },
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
  final TransactionDetailsTitle title;
  final VoidCallback? onClose;
  final bool fromHistory;
  final bool busy;
  final bool loading;

  /// What the loading skeleton says; null for the plain loading wording.
  final TransactionDetailsNoticeText? loadingMessage;
  final String? errorMessage;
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
    this.loadingMessage,
    this.errorMessage,
    this.onRetry,
    this.hero,
    this.rows = const [],
    this.extras = const [],
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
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
            title: title.resolve(context),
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
            child: BullDetailsSkeleton(
              loadingLabel:
                  loadingMessage?.resolve(context) ?? loc.txDetailsLoading,
            ),
          ),
          (_, final error?) => Padding(
            padding: const EdgeInsets.all(BullSpacing.lg),
            child: Center(
              child: BullErrorState(
                message: error,
                retryLabel: loc.transactionDetailsRetry,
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
                  label: actions.first.kind.resolve(context),
                  onPressed: actions.first.onPressed,
                ),
                secondary: [
                  for (final action in actions.skip(1))
                    BullStackAction(
                      label: action.kind.resolve(context),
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
  final VoidCallback onDelete;

  const TransactionDetailsNote({
    super.key,
    required this.note,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final loc = TransactionsLocalizations.of(context);
    return BullNoteRow(
      note: note,
      label: loc.transactionNoteHint,
      deleteLabel: MaterialLocalizations.of(context).deleteButtonTooltip,
      onDelete: onDelete,
      copiedMessage: loc.copiedToClipboard,
      copyLabel: loc.txDetailsCopy,
    );
  }
}

class TransactionDetailsNotice extends StatelessWidget {
  final List<TransactionDetailsNoticeText> messages;
  final BullNoticeTone tone;
  final Widget? action;

  const TransactionDetailsNotice({
    super.key,
    required this.messages,
    required this.tone,
    this.action,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md),
    child: BullNotice(
      body: [for (final message in messages) message.resolve(context)]
          .where((text) => text.trim().isNotEmpty)
          .toSet()
          .join('\n\n'),
      tinted: true,
      tone: tone,
      action: action,
    ),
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
