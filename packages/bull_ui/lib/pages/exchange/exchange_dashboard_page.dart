import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/feedback/bull_refresh_indicator.dart'
    show BullRefreshLineAnchor;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

import '../overview/home_hero_backdrop.dart';
import '../overview/wallet_detail_balance_amount.dart';

class ExchangeDashboardPage extends StatelessWidget {
  final String depositButton;
  final String withdrawButton;
  final Widget top;
  final Widget announcements;

  /// Notices above the rows: failures and verification.
  final List<Widget> notices;

  /// The rows of one hairline list: Recurring buy, Auto-buy, Limit orders.
  final List<Widget> rows;
  final Future<void> Function() onRefresh;
  final bool Function(BuildContext) chartVisible;
  final void Function(BuildContext) onHideChart;
  final VoidCallback onDeposit;
  final VoidCallback onWithdraw;
  final VoidCallback onExit;
  final VoidCallback onOpenSettings;

  const ExchangeDashboardPage({
    required this.depositButton,
    required this.withdrawButton,
    required this.top,
    required this.announcements,
    this.notices = const [],
    required this.rows,
    required this.onRefresh,
    required this.chartVisible,
    required this.onHideChart,
    required this.onDeposit,
    required this.onWithdraw,
    required this.onExit,
    required this.onOpenSettings,
    super.key,
  });

  @override
  Widget build(BuildContext context) =>
      BullRefreshLineAnchor(builder: (line) => _buildDashboard(context, line));

  Widget _buildDashboard(BuildContext context, Widget line) {
    return Stack(
      children: [
        BullPullableBody(
          onRefresh: onRefresh,
          slowPlane: top,
          pinSlowPlane: true,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The wallet home's gap under its shortcuts card.
                    const Gap(13),
                    announcements,
                    for (final notice in notices) ...[
                      notice,
                      const Gap(BullSpacing.sm),
                    ],
                    BullListGroup(children: rows),
                    const Gap(BullSpacing.sm),
                  ],
                ),
              ),
            ),
          ],
          // The wallet home's Receive/Send bar: same buttons, size and inset.
          bottomChild: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 13.0,
                vertical: 16.0,
              ),
              child: BullReceiveSendButtons(
                receiveLabel: depositButton,
                sendLabel: withdrawButton,
                onReceive: onDeposit,
                onSend: onWithdraw,
                sendIcon: Icons.arrow_upward,
              ),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Builder(
            builder: (context) {
              final showChart = chartVisible(context);

              final bar = AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                centerTitle: true,
                leading: Padding(
                  // 48 dp targets keep the back arrow where it was at 16.
                  padding: EdgeInsets.only(left: showChart ? 16.0 : 4.0),
                  child: showChart
                      ? IconButton(
                          tooltip: MaterialLocalizations.of(context)
                              .backButtonTooltip,
                          icon: Icon(
                            Icons.arrow_back,
                            color: context.bull.onPrimary,
                            size: 24,
                          ),
                          onPressed: () => onHideChart(context),
                        )
                      // Aligned, the button keeps its 48 dp target instead
                      // of stretching over the whole leading slot.
                      : Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: BackButton(
                            color: context.bull.onPrimary,
                            onPressed: onExit,
                          ),
                        ),
                ),
                leadingWidth: 56,
                actionsIconTheme: IconThemeData(
                  color: context.bull.onPrimary,
                  size: 24,
                ),
                // 8 + the 48 dp settings target keep its icon 16 from the edge.
                actionsPadding: const EdgeInsets.only(right: 8),
                actions: showChart
                    ? null
                    : [
                        IconButton(
                          tooltip: BullUiLocalizations.of(context)
                              .exchangeAccountTitle,
                          onPressed: onOpenSettings,
                          iconSize: 24,
                          color: context.bull.onPrimary,
                          style: IconButton.styleFrom(
                            minimumSize: const Size.square(
                              BullSizes.touchTarget,
                            ),
                            padding: const EdgeInsets.all(12),
                          ),
                          icon: const Icon(Icons.person_outline),
                        ),
                      ],
              );
              return BullRefreshLineAnchor.below(bar, line);
            },
          ),
        ),
      ],
    );
  }
}

/// Prototype `ex-dash` hero, laid out as the wallet home's: the account
/// balance over the patterned backdrop, the other currencies under it, and
/// the shortcuts straddling the bottom edge.
class ExchangeDashboardTop extends StatelessWidget {
  /// The tracked label above the balance ("Exchange balance").
  final String label;

  /// The main balance before display formatting.
  final double amount;

  /// The main balance's currency code, drawn as its unit.
  final String currencyCode;

  /// The other balances ("EUR 317"), and a "+N" for those left out.
  final List<String> others;
  final Widget actions;
  final Widget chart;
  final bool showChart;

  const ExchangeDashboardTop({
    required this.label,
    required this.amount,
    required this.currencyCode,
    this.others = const [],
    required this.actions,
    required this.chart,
    required this.showChart,
    super.key,
  });

  /// Minimum height of the dark area behind the balance: the height of the
  /// wallet home's, whose balance carries a fiat line this one lacks, so the
  /// backdrop ends and the shortcuts sit at the same place on both homes.
  static const double _balanceAreaHeight = 227;

  /// Height of the price chart when it replaces the balance.
  static const double _chartHeight = 264;

  /// Distance from the top of the dark area down to the label.
  static const double _labelTopSpacing = 92;

  /// Backdrop kept visible between the balance and the shortcuts card.
  static const double _actionsTopSpacing = 25;

  static double _actionsOverhang(BuildContext context) =>
      BullShortcutBar.heightOf(context) / 2;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          bottom: _actionsOverhang(context),
          child: BullPullableBody.stationaryBackdrop(
            child: const HomeHeroBackdrop(),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _balanceAreaHeight),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                transitionBuilder: (child, animation) => SlideTransition(
                  position:
                      Tween<Offset>(
                        begin: const Offset(1.0, 0.0),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeInOut,
                        ),
                      ),
                  child: child,
                ),
                child: showChart
                    ? SizedBox(
                        key: const ValueKey('chart'),
                        height: _chartHeight,
                        child: chart,
                      )
                    : _balance(context),
              ),
            ),
            const SizedBox(height: _actionsTopSpacing),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13.0),
              child: actions,
            ),
          ],
        ),
      ],
    );
  }

  Widget _balance(BuildContext context) {
    final muted = context.bull.walletHeroMuted;
    return SizedBox(
      key: const ValueKey('balances'),
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Gap(_labelTopSpacing),
            Text(
              label.toUpperCase(),
              style: context.bullType.sectionLabel.copyWith(color: muted),
            ),
            const Gap(6),
            MergeSemantics(
              child: WalletDetailAmountText(
                amount: FormatAmount.fiatMagnitude(amount),
                unit: currencyCode,
              ),
            ),
            if (others.isNotEmpty) ...[
              const Gap(BullSpacing.sm),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final other in others)
                    BullBadge(
                      label: other,
                      background: Colors.transparent,
                      foreground: muted,
                      radius: 0,
                      border: Border.all(
                        color: context.bull.onPrimary.withValues(alpha: .2),
                      ),
                      textStyle: context.bullType.caption.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: BullSpacing.xs,
                        vertical: 4,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
