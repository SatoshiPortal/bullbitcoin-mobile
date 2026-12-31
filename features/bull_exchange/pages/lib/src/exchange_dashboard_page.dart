import '../generated/l10n/exchange_localizations.dart'
    show ExchangeLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;

import 'package:overview_pages/overview_pages.dart' show WalletDetailAmountText;

class ExchangeDashboardPage extends StatelessWidget {
  final Widget top;
  final Widget? announcements;

  /// Notices above the rows: failures and verification.
  final List<Widget> notices;

  /// The rows of one hairline list: Recurring buy, Auto-buy, Limit orders.
  final List<Widget> rows;
  final Future<void> Function() onRefresh;
  final VoidCallback onDeposit;
  final VoidCallback onWithdraw;
  final VoidCallback onExit;
  final VoidCallback onOpenSettings;

  /// Shown on the support button; nothing at zero.
  final int unreadSupportMessages;

  const ExchangeDashboardPage({
    required this.top,
    this.announcements,
    this.notices = const [],
    required this.rows,
    required this.onRefresh,
    required this.onDeposit,
    required this.onWithdraw,
    required this.onExit,
    required this.onOpenSettings,
    this.unreadSupportMessages = 0,
    super.key,
  });

  /// Height the pinned Deposit/Withdraw bar occupies: a button and its padding.
  static const double _bottomBarHeight = BullSizes.button + 16.0 * 2;

  @override
  Widget build(BuildContext context) =>
      BullRefreshLineAnchor(builder: (line) => _buildDashboard(context, line));

  Widget _buildDashboard(BuildContext context, Widget line) {
    final loc = ExchangeLocalizations.of(context);
    return Stack(
      children: [
        BullPullableBody(
          onRefresh: onRefresh,
          slowPlane: top,
          pinSlowPlane: true,
          slivers: [
            // Outside the page padding: the section brings its own insets.
            if (announcements case final announcements?)
              SliverToBoxAdapter(child: announcements),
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
          // The last row scrolls clear of the pinned Deposit/Withdraw bar.
          bottomInset: _bottomBarHeight + MediaQuery.paddingOf(context).bottom,
        ),
        // The wallet home's Receive/Send bar: same buttons, size and inset, pinned over the body so it stays on screen however long the content is.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 13.0,
                vertical: 16.0,
              ),
              child: BullReceiveSendButtons(
                receiveLabel: loc.exchangeHomeDepositButton,
                sendLabel: loc.exchangeHomeWithdrawButton,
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
          child: BullRefreshLineAnchor.below(
            AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              centerTitle: true,
              leading: Padding(
                // 48 dp targets keep the back arrow where it was at 16.
                padding: const EdgeInsets.only(left: 4.0),
                // Aligned, the button keeps its 48 dp target instead
                // of stretching over the whole leading slot.
                child: Align(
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
              actions: [
                SizedBox.square(
                  dimension: BullSizes.touchTarget,
                  child: BullSupportButton.icon(
                    label: loc.exchangeSupportChatTitle,
                    unreadCount: unreadSupportMessages,
                  ),
                ),
                IconButton(
                  tooltip: ExchangeLocalizations.of(context)
                      .exchangeDashboardAccountTooltip,
                  onPressed: onOpenSettings,
                  iconSize: 24,
                  color: context.bull.onPrimary,
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(BullSizes.touchTarget),
                    padding: const EdgeInsets.all(12),
                  ),
                  icon: const Icon(Icons.person_outline),
                ),
              ],
            ),
            line,
          ),
        ),
      ],
    );
  }
}

/// One of the account's balances, before display formatting.
typedef ExchangeDashboardBalance = ({String currencyCode, double amount});

/// Prototype `ex-dash` hero, laid out as the wallet home's: the account
/// balance over the patterned backdrop, the other currencies under it, and
/// the shortcuts straddling the bottom edge.
class ExchangeDashboardTop extends StatelessWidget {
  /// The main balance before display formatting.
  final double amount;

  /// The main balance's currency code, drawn as its unit.
  final String currencyCode;

  final bool hideAmounts;

  /// The other balances, shown as "EUR 317" under the main one.
  final List<ExchangeDashboardBalance> others;

  /// How many balances [others] leaves out, shown as "+N" when above zero.
  final int moreCount;

  /// Called with the currency of a tapped balance, to make it the main one.
  final ValueChanged<String> onBalance;

  /// Called when "+N" is tapped, to list every balance.
  final VoidCallback onMore;
  final Widget actions;

  const ExchangeDashboardTop({
    required this.amount,
    required this.currencyCode,
    this.hideAmounts = false,
    this.others = const [],
    this.moreCount = 0,
    required this.onBalance,
    required this.onMore,
    required this.actions,
    super.key,
  });

  /// Minimum height of the dark area behind the balance: the height of the
  /// wallet home's, whose balance carries a fiat line this one lacks, so the
  /// backdrop ends and the shortcuts sit at the same place on both homes.
  static const double _balanceAreaHeight = 227;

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
              child: Stack(
                alignment: Alignment.center,
                children: [_balance(context)],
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
    final loc = ExchangeLocalizations.of(context);
    final whole = NumberFormat('#,##0');
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Gap(_labelTopSpacing),
            Text(
              loc.exchangeHomeBalanceLabel.toUpperCase(),
              style: context.bullType.sectionLabel.copyWith(color: muted),
            ),
            const Gap(6),
            MergeSemantics(
              child: WalletDetailAmountText(
                amount: hideAmounts ? '**' : FormatAmount.fiatMagnitude(amount),
                unit: currencyCode,
              ),
            ),
            if (others.isNotEmpty) ...[
              // No gap or run spacing: the 48 dp targets bring their own.
              Wrap(
                spacing: 6,
                children: [
                  for (final (:currencyCode, :amount) in others)
                    _balanceLabel(
                      context,
                      label: hideAmounts
                          ? currencyCode
                          : '$currencyCode ${whole.format(amount)}',
                      semanticLabel: hideAmounts
                          ? loc.exchangeBalanceOf(currencyCode)
                          : '${loc.exchangeBalanceOf(currencyCode)}, '
                                '${whole.format(amount)}',
                      onTap: () => onBalance(currencyCode),
                    ),
                  if (moreCount > 0)
                    _balanceLabel(
                      context,
                      label: '+$moreCount',
                      semanticLabel: loc.exchangeShowAllBalances(moreCount),
                      onTap: onMore,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _balanceLabel(
    BuildContext context, {
    required String label,
    required String semanticLabel,
    required VoidCallback onTap,
  }) => Semantics(
    button: true,
    label: semanticLabel,
    onTap: onTap,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: BullSizes.touchTarget,
          minHeight: BullSizes.touchTarget,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 1,
          heightFactor: 1,
          child: BullBadge(
            label: label,
            background: Colors.transparent,
            foreground: context.bull.walletHeroMuted,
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
        ),
      ),
    ),
  );
}
