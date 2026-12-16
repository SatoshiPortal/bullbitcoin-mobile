import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef TransactionDetailsHeroData = ({
  String magnitude,
  String unit,
  BullAmountSign sign,
  String? caption,
  VoidCallback? onToggleUnit,
});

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
  final Widget? hero;
  final TransactionDetailsHeroData? heroData;
  final Widget? rows;
  final List<BullDetailsTableItem> rowItems;
  final List<Widget> extras;
  final List<BullStackAction> actions;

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
    this.heroData,
    this.rows,
    this.rowItems = const [],
    this.extras = const [],
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final heroWidget =
        hero ??
        switch (heroData) {
          final data? => BullAmountHero(
            amount: data.magnitude,
            unit: data.unit,
            sign: data.sign,
            status: data.caption,
          ),
          null => null,
        };
    final rowsWidget = rows ?? BullDetailsTable(items: rowItems);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        forceMaterialTransparency: true,
        flexibleSpace: TransactionDetailsTopBar(
          title: title,
          onClose: onClose,
          fromHistory: fromHistory,
        ),
        bottom: busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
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
                rowsWidget,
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
                primary: actions.first,
                secondary: actions.skip(1).toList(),
              ),
            ),
    );
  }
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
