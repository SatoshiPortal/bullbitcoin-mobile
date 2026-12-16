import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The shared shell for the exchange dashboard and its verification route.
final class ExchangeDashboardSurface extends StatelessWidget {
  final Widget body;

  const ExchangeDashboardSurface({required this.body, super.key});

  @override
  Widget build(BuildContext context) =>
      Scaffold(extendBodyBehindAppBar: true, body: body);
}

final class ExchangeDashboardStatus extends StatelessWidget {
  final VoidCallback onExit;
  final ({String message, String retryLabel, VoidCallback onRetry})? failure;

  const ExchangeDashboardStatus.loading({required this.onExit, super.key})
    : failure = null;

  const ExchangeDashboardStatus.failure({
    required this.onExit,
    required String message,
    required String retryLabel,
    required VoidCallback onRetry,
    super.key,
  }) : failure = (message: message, retryLabel: retryLabel, onRetry: onRetry);

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (failure case final failure?)
        Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: BullErrorState(
              message: failure.message,
              retryLabel: failure.retryLabel,
              onRetry: failure.onRetry,
            ),
          ),
        )
      else
        const Align(
          alignment: Alignment.topCenter,
          child: SafeArea(child: BullFadingLinearProgress(trigger: true)),
        ),
      Positioned(
        top: 0,
        left: 0,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: BackButton(onPressed: onExit),
          ),
        ),
      ),
    ],
  );
}

class ExchangeDashboardPage extends StatelessWidget {
  final String depositButton;
  final String withdrawButton;
  final String settingsScreenTitle;
  final Widget top;
  final Widget? announcements;
  final List<Widget> cards;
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
    required this.settingsScreenTitle,
    required this.top,
    this.announcements,
    required this.cards,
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
  Widget build(BuildContext context) {
    return Stack(
      children: [
        BullPullableBody(
          onRefresh: onRefresh,
          slivers: [
            PinnedHeaderSliver(
              child: Semantics(
                container: true,
                customSemanticsActions: {
                  CustomSemanticsAction(
                    label: MaterialLocalizations.of(context)
                        .refreshIndicatorSemanticLabel,
                  ): onRefresh,
                },
                child: top,
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    const Gap(12),
                    for (final card in cards) ...[card, const Gap(12)],
                    ?announcements,
                  ],
                ),
              ),
            ),
          ],
          bottomChild: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: BullButton.secondary(
                    iconData: Icons.arrow_downward,
                    label: depositButton,
                    iconFirst: true,
                    onPressed: onDeposit,
                  ),
                ),
                const Gap(4),
                Expanded(
                  child: BullButton.secondary(
                    iconData: Icons.arrow_upward,
                    label: withdrawButton,
                    iconFirst: true,
                    onPressed: onWithdraw,
                  ),
                ),
              ],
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

              return AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                centerTitle: true,
                title: showChart
                    ? null
                    : const Image(
                        image: BullBrandAssets.mark,
                        width: 40,
                        height: 40,
                      ),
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
                          tooltip: settingsScreenTitle,
                          onPressed: onOpenSettings,
                          icon: Image(
                            image: BullBrandAssets.settings,
                            width: 32,
                            height: 32,
                            color: context.bull.onPrimary,
                          ),
                        ),
                      ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class ExchangeDashboardTop extends StatelessWidget {
  final List<String> balances;
  final Widget actions;
  final Widget? chart;
  final bool showChart;

  const ExchangeDashboardTop({
    required this.balances,
    required this.actions,
    this.chart,
    required this.showChart,
    super.key,
  });

  static const double _balanceAreaHeight = 264 + 78;

  static double _actionsOverhang(BuildContext context) =>
      BullQuickActionBar.heightOf(context) / 2;

  @override
  Widget build(BuildContext context) {
    final chart = this.chart;
    final balanceTextStyle = switch (balances.length) {
      0 => context.bullType.display,
      1 => context.bullType.display,
      2 => context.bullType.headline,
      _ => context.bullType.subtitle.copyWith(fontWeight: FontWeight.w700),
    };

    final topGap = balances.length > 3 ? 32.0 : 46.0;

    return SizedBox(
      height: _balanceAreaHeight + _actionsOverhang(context),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: context.bull.secondaryFixed,
                height: _balanceAreaHeight,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      transitionBuilder: (child, animation) {
                        return SlideTransition(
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
                        );
                      },
                      child: showChart && chart != null
                          ? KeyedSubtree(
                              key: const ValueKey('chart'),
                              child: chart,
                            )
                          : _BalancesView(
                              key: const ValueKey('balances'),
                              balances: balances,
                              balanceTextStyle: balanceTextStyle,
                              topGap: topGap,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13.0),
              child: actions,
            ),
          ),
        ],
      ),
    );
  }
}

class _BalancesView extends StatelessWidget {
  const _BalancesView({
    super.key,
    required this.balances,
    required this.balanceTextStyle,
    required this.topGap,
  });

  final List<String> balances;
  final TextStyle? balanceTextStyle;
  final double topGap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Gap(topGap),
        if (balances.isEmpty)
          BullText(
            '0.00',
            style: balanceTextStyle?.copyWith(
              color: context.bull.onSecondaryFixed,
              fontWeight: FontWeight.w500,
            ),
          )
        else
          ...balances.map(
            (b) => BullText(
              b,
              style: balanceTextStyle?.copyWith(
                color: context.bull.onSecondaryFixed,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    );
  }
}
