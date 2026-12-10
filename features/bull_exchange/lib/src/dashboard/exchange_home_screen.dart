import 'package:bull_ui/pages.dart';

import '../exchange_l10n.dart';
import '../autobuy/autobuy_mount.dart';
import '../funding/fund_exchange_router.dart';
import 'announcement_banner.dart';
import 'dca_list_tile.dart';
import 'exchange_home_kyc_card.dart';
import 'exchange_home_top_section.dart';
import '../session/exchange_state.dart';

import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:exchange/exchange.dart';
import 'package:preferences/preferences.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullErrorState, BullFadingLinearProgress, BullInfoCard;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

/// The session state the dashboard renders.
typedef ExchangeDashboardState = ExchangeState;

class ExchangeHomeScreen extends StatelessWidget {
  final ExchangeDashboardState Function(BuildContext) watchDashboard;

  final Exchange Function() exchange;
  final Preferences Function() preferences;
  final String brandAsset;
  final String settingsAsset;
  final Future<void> Function() refreshAccount;
  final Future<void> Function() stopDca;
  final VoidCallback onOpenDca;
  final VoidCallback onWithdraw;
  final String Function(BuildContext, ExchangeFailure) failureMessage;
  final List<Widget> homeCards;
  final VoidCallback onHomeRefresh;
  final VoidCallback onOpenSettings;

  /// The quick action row the host provides, as on Wallet Home.
  final Widget Function(BuildContext) quickActions;
  final VoidCallback onExit;

  const ExchangeHomeScreen({
    required this.watchDashboard,
    required this.exchange,
    required this.preferences,
    required this.brandAsset,
    required this.settingsAsset,
    required this.refreshAccount,
    required this.stopDca,
    required this.onOpenDca,
    required this.onWithdraw,
    required this.failureMessage,
    required this.homeCards,
    required this.onHomeRefresh,
    required this.onOpenSettings,
    required this.quickActions,
    required this.onExit,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final ExchangeLoaded state;
    switch (watchDashboard(context)) {
      case ExchangeLoadFailed(:final failure):
        return _WithExit(
          onExit: onExit,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: BullErrorState(
                message: failureMessage(context, failure),
                retryLabel: context.loc.retry,
                onRetry: refreshAccount,
              ),
            ),
          ),
        );
      case ExchangeSignedOut() || ExchangeLoading():
        return _WithExit(
          onExit: onExit,
          child: const Align(
            alignment: Alignment.topCenter,
            child: SafeArea(child: BullFadingLinearProgress(trigger: true)),
          ),
        );
      case final ExchangeLoaded loaded:
        state = loaded;
    }
    final summary = state.summary;
    final getUserSummaryFailure = switch (state.refresh) {
      RefreshFailed(:final failure) => failure,
      RefreshIdle() || Refreshing() => null,
    };
    final stopDcaFailure = switch (state.dcaStop) {
      DcaStopFailed(:final failure) => failure,
      DcaStopIdle() || DcaStopping() => null,
    };
    final announcements = switch (state.announcements) {
      AnnouncementsShown(:final items) => items,
      AnnouncementsLoading() ||
      AnnouncementsUnavailable() => const <Announcement>[],
    };
    final isFullyVerified = summary.isFullyVerifiedKycLevel;
    final dca = summary.dca;
    final autoBuy = summary.autoBuy;
    final isFundingRestricted = summary.isFundingRestricted;

    return ExchangeDashboardPage(
      depositButton: context.loc.exchangeHomeDepositButton,
      withdrawButton: context.loc.exchangeHomeWithdrawButton,
      settingsScreenTitle: context.loc.settingsScreenTitle,
      onRefresh: () async {
        onHomeRefresh();
        await refreshAccount();
      },
      onDeposit: () => context.pushNamed(FundExchangeRoute.fundExchange.name),
      onWithdraw: onWithdraw,
      onExit: onExit,
      onOpenSettings: onOpenSettings,
      top: ExchangeHomeTopSection(
        actions: quickActions(context),
        balances: state.displayBalances,
      ),
      chartVisible: BitcoinPriceFeature.watchChartVisible,
      onHideChart: BitcoinPriceFeature.hideChart,
      brand: Image.asset(brandAsset, width: 40, height: 40),
      settingsIcon: Image.asset(
        settingsAsset,
        width: 32,
        height: 32,
        color: context.appColors.onPrimary,
      ),
      cards: [
        if (getUserSummaryFailure != null)
          BullInfoCard(
            description: failureMessage(context, getUserSummaryFailure),
            tagColor: context.appColors.error,
            bgColor: context.appColors.errorContainer,
            onTap: refreshAccount,
          ),
        if (stopDcaFailure != null)
          BullInfoCard(
            description: failureMessage(context, stopDcaFailure),
            tagColor: context.appColors.error,
            bgColor: context.appColors.errorContainer,
            onTap: stopDca,
          ),
        if (!isFullyVerified)
          ExchangeHomeKycCard(
            isKycLight: summary.isLightKycLevel,
            isKycLimited: summary.isLimitedKycLevel,
          ),
        DcaListTile(
          hasDcaActive: dca.isActive,
          dca: dca,
          onActivate: onOpenDca,
          onDeactivate: stopDca,
        ),
        ExchangeAutoBuyCard(
          exchange: exchange,
          isActive: autoBuy.isActive,
          isRestricted: isFundingRestricted,
          onStatusChanged: refreshAccount,
        ),
        ...homeCards,
      ],
      announcements: AnnouncementBanner(announcements: announcements),
    );
  }
}

/// Trade has no tab bar, and iOS has no system back: states without the
/// account toolbar still offer the way back to the wallet.
class _WithExit extends StatelessWidget {
  const _WithExit({required this.onExit, required this.child});

  final VoidCallback onExit;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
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
