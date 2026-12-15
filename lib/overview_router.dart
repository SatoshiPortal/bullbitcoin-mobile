import 'dart:async';

import 'package:apocalypse/apocalypse.dart';
import 'package:backups/backups.dart';
import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bitcoin_price/bitcoin_price.dart';
import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:bull_ark/ark_ui.dart' show ArkHomeCard;
import 'package:bull_ui/pages.dart';
import 'package:bull_quick_actions/bull_quick_actions.dart';
import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullDisclosureLink, Gap;
import 'package:coins/coins.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network/network.dart';
import 'package:onboarding/onboarding.dart';
import 'package:onboarding/setup.dart' show OnboardingFeature;
import 'package:overview/catalogue.dart';
import 'package:overview/detail.dart';
import 'package:overview/overview.dart';
import 'package:overview/routes.dart';
import 'package:post_apocalypse/post_apocalypse.dart';
import 'package:post_apocalypse/setup.dart' show PostApocalypseFeature;
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, NetworkCapability, Result;
import 'package:provisioning/provisioning.dart' show NetworkWalletProvisioning;
import 'package:receive/receive.dart';
import 'package:receive/routes.dart';
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:send/send.dart';
import 'package:settings/settings.dart';
import 'package:silent/silent.dart' show SilentNavigation;
import 'package:swap_feature/swap_feature.dart' show SwapNavigation;
import 'package:sync/sync.dart' show WalletKey;
import 'package:transactions/transactions.dart';

import 'package:bb_mobile/generated/flutter_gen/assets.gen.dart';
import 'package:bb_mobile/localization/app_localizations_context.dart';
import 'package:bb_mobile/locator.dart';
import 'package:go_router/go_router.dart';

/// Composition of Overview's wallet screens with their feature-owned slots.
abstract final class OverviewRouter {
  static GoRoute walletHomeRoute({
    required ArkForegroundHost? arkHost,
    required QuickActionsCubit Function() quickActions,
    required void Function(BuildContext, QuickAction) onQuickAction,
    required void Function(BuildContext) onCustomizeQuickActions,
    required ExchangePromptCubit Function() exchangePrompt,
    required void Function(BuildContext) onActivateExchange,
    required int Function(BuildContext) watchUnreadSupportMessages,
    required Widget Function() announcements,
    required NetworkWalletProvisioning Function() networkWalletProvisioning,
  }) => GoRoute(
    name: WalletRoute.walletHome.name,
    path: WalletRoute.walletHome.path,
    pageBuilder: (context, state) => NoTransitionPage(
      key: state.pageKey,
      child: Builder(
        builder: (context) {
          final home = locator<OverviewHomeController>();
          return OverviewHomeView(
            controller: home,
            homePath: WalletRoute.walletHome.path,
            empty: _EmptyNetworkHome(provisioning: networkWalletProvisioning),
            header:
                (
                  context, {
                  required int? totalSat,
                  required bool isLoading,
                  required bool? hideAmounts,
                }) {
                  Widget buildHeader(BuildContext context, Widget? badge) =>
                      overviewHomeHeader(
                        context,
                        actions: WalletQuickActions(
                          quickActions: quickActions(),
                          onAction: onQuickAction,
                          onCustomize: onCustomizeQuickActions,
                          exchangePrompt: exchangePrompt(),
                          onActivateExchange: onActivateExchange,
                          unreadSupportMessages: watchUnreadSupportMessages(
                            context,
                          ),
                        ),
                        background: AssetImage(Assets.backgrounds.bgRed.path),
                        badge: badge,
                        totalSat: totalSat,
                        isLoading: isLoading,
                        hideAmounts: hideAmounts,
                        onCurrencyChanged: Settings.changeDisplayCurrency,
                      );
                  if (!locator.isRegistered<Apocalypse>()) {
                    return buildHeader(context, null);
                  }
                  return ApocalypseHomeBadgeBuilder(
                    apocalypse: locator<Apocalypse>(),
                    builder: buildHeader,
                  );
                },
            announcements: announcements(),
            consolidation: ValueListenableBuilder<OverviewHomeState>(
              valueListenable: home,
              builder: (context, current, _) => HomeConsolidationBanner(
                consolidation: context.read<Consolidation>(),
                isRefreshing: current.isRefreshing,
                wallets: overviewConsolidationWallets(
                  current.rows,
                  defaultLiquidLabel:
                      context.loc.globalDefaultLiquidWalletLabel,
                ),
              ),
            ),
            backupWarning: BackupCard(
              icon: AssetImage(Assets.misc.passwordbook.path),
              onTap: () => BackupsNavigation.start(context),
            ),
            walletPickerCopy: _pickerCopy(context),
            warningsCopy: _warningsCopy(context),
            onOpenWallet: (selection) => context.pushNamed(
              WalletRoute.walletDetail.name,
              pathParameters: {'walletId': selection.key.id},
            ),
            onOpenWarning: (destination) => switch (destination) {
              HomeWarningDestination.electrum => NetworkNavigation.open(
                context,
                section: NetworkSection.electrum,
              ),
              HomeWarningDestination.tor => NetworkNavigation.open(
                context,
                section: NetworkSection.tor,
              ),
              HomeWarningDestination.swap => SwapNavigation.openSettings(
                context,
              ),
            },
            onOpenSilent: () => SilentNavigation.openWallet(context),
            ark: (refresh, scope) {
              final pa = locator.isRegistered<PostApocalypse>()
                  ? locator<PostApocalypse>()
                  : locator.isRegistered<PostApocalypseFeature>()
                  ? locator<PostApocalypseFeature>().postApocalypse
                  : null;
              final paCard = pa == null
                  ? null
                  : PostApocalypseHomeCard(
                      facade: pa,
                      refresh: refresh,
                      fiatBuilder: walletCardFiat,
                    );
              if (arkHost == null) return paCard ?? const SizedBox.shrink();
              final arkCard = NetworkCapabilityVisibility(
                capability: NetworkCapability.ark,
                child: ArkHomeCard(
                  key: ValueKey(scope),
                  host: arkHost,
                  refresh: refresh,
                  scope: scope,
                  buildCard: overviewArkCard,
                ),
              );
              if (pa == null || paCard == null) return arkCard;
              return Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  paCard,
                  ValueListenableBuilder<bool>(
                    valueListenable: pa.activated,
                    builder: (_, active, child) => Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .stretch,
                      children: [if (active) const Gap(8), ?child],
                    ),
                    child: arkCard,
                  ),
                ],
              );
            },
            bottomActions: OverviewWalletButtons.home(
              receiveLabel: context.loc.walletButtonReceive,
              sendLabel: context.loc.walletButtonSend,
              onReceive: (target) => _openReceive(context, target),
              onSend: (key) => unlessSendingOff(
                context,
                () => SendNavigation.open(context, wallet: key),
                walletId: key?.id,
              ),
            ),
          );
        },
      ),
    ),
  );

  static GoRoute walletDetailRoute({
    required Widget Function(String walletId, Widget child) scopeWalletHistory,
    required Future<void> Function(BuildContext, WalletKey) onOpenCoins,
    required Future<Result<CoinSummary, CoinsFailure>> Function(String)
    loadCoinSummary,
  }) => GoRoute(
    name: WalletRoute.walletDetail.name,
    path: WalletRoute.walletDetail.path,
    builder: (context, state) {
      final walletId = state.pathParameters['walletId'];
      if (walletId == null) return const SizedBox.shrink();
      return _SelectedWalletHome(
        key: ValueKey(walletId),
        walletId: walletId,
        scopeWalletHistory: scopeWalletHistory,
        onOpenCoins: onOpenCoins,
        loadCoinSummary: loadCoinSummary,
      );
    },
  );

  /// Builds the sending-off notice (with Migrate when eligible) for a wallet.
  @visibleForTesting
  static Widget sendingOffNoticeForWallet(
    BuildContext context, {
    required WalletKey key,
    required WalletSigner signer,
    required bool isDefault,
    required BigInt? balanceSat,
  }) {
    if (signer == WalletSigner.none || !locator.isRegistered<Apocalypse>()) {
      return const SizedBox.shrink();
    }
    final apocalypse = locator<Apocalypse>();
    final pa = locator.isRegistered<PostApocalypse>()
        ? locator<PostApocalypse>()
        : null;
    return ListenableBuilder(
      listenable: Listenable.merge([
        apocalypse.sendingOff,
        apocalypse.receivingOff,
        ?pa?.activated,
      ]),
      builder: (context, _) {
        final isBitcoin = key.network is BitcoinNetwork;
        final sendingOff = apocalypse.sendingOff.value;
        final receivingOff = isBitcoin && apocalypse.receivingOff.value;
        if (!sendingOff && !receivingOff) return const SizedBox.shrink();
        final canMigrate =
            (pa?.activated.value ?? false) &&
            isDefault &&
            isBitcoin &&
            (balanceSat ?? BigInt.zero) > BigInt.zero;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SendingOffNotice(
            sendingOff: sendingOff,
            receivingOff: receivingOff,
            onMigrate: canMigrate
                ? () => openPostApocalypseMigration(context, key.id)
                : null,
          ),
        );
      },
    );
  }
}

class _SelectedWalletHome extends StatefulWidget {
  final String walletId;
  final Widget Function(String, Widget) scopeWalletHistory;
  final Future<void> Function(BuildContext, WalletKey) onOpenCoins;
  final Future<Result<CoinSummary, CoinsFailure>> Function(String)
  loadCoinSummary;

  const _SelectedWalletHome({
    super.key,
    required this.walletId,
    required this.scopeWalletHistory,
    required this.onOpenCoins,
    required this.loadCoinSummary,
  });

  @override
  State<_SelectedWalletHome> createState() => _SelectedWalletHomeState();
}

class _SelectedWalletHomeState extends State<_SelectedWalletHome> {
  late final OverviewCatalogue _catalogue = locator<OverviewCatalogue>();
  late final OverviewDetailController _controller =
      OverviewDetailController.byId(
        catalogue: _catalogue,
        walletId: widget.walletId,
      );
  late final Stream<void> _syncCompletions = locator<OverviewHomeController>()
      .refreshCompletions();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverviewSelectedWalletDetail(
    controller: _controller,
    defaultBitcoinLabel: context.loc.globalDefaultBitcoinWalletLabel,
    defaultLiquidLabel: context.loc.globalDefaultLiquidWalletLabel,
    unavailableMessage: context.loc.walletLoadFailed,
    home: locator<OverviewHomeController>(),
    settings: IconButton(
      tooltip: context.loc.settingsWalletSettingsTitle,
      onPressed: () => SettingsNavigation.openWalletDetails(
        context,
        walletId: widget.walletId,
      ),
      icon: Image.asset(
        Assets.icons.settingsLine.path,
        width: 24,
        height: 24,
        color: context.appColors.onSurface,
      ),
    ),
    scopeWalletHistory: widget.scopeWalletHistory,
    refreshPrice: (context) => BitcoinPriceFeature.refresh(context),
    refreshWalletHistory: (context) => WalletHistoryScope.refresh(
      context,
      () => locator<OverviewHomeController>().refresh(),
    ),
    balanceCard: (context, wallet) => overviewDetailBalanceCard(
      wallet: wallet,
      bitcoinBackground: AssetImage(Assets.backgrounds.bgSecureWallet.path),
      liquidBackground: AssetImage(Assets.backgrounds.bgInstantWallet.path),
      eyeToggle: ValueListenableBuilder<OverviewHomeState>(
        valueListenable: locator<OverviewHomeController>(),
        builder: (context, state, _) => EyeToggle(
          hideAmounts: state.hideAmounts,
          showLabel: context.loc.walletShowAmountsTooltip,
          hideLabel: context.loc.walletHideAmountsTooltip,
          onChanged: (hide) => Settings.setAmountsHidden(context, hide),
        ),
      ),
      fiatBalance: (balanceSat) => HomeFiatBalance(
        onCurrencyChanged: Settings.changeDisplayCurrency,
        balanceSat: balanceSat,
      ),
      syncingIndicator: const TxsSyncingIndicator(),
    ),
    notice: (context, wallet) => OverviewRouter.sendingOffNoticeForWallet(
      context,
      key: wallet.key,
      signer: wallet.signer,
      isDefault: wallet.isDefault,
      balanceSat: wallet.balanceSat,
    ),
    consolidation: (context, wallet) =>
        ValueListenableBuilder<OverviewHomeState>(
          valueListenable: locator<OverviewHomeController>(),
          builder: (context, state, _) => ConsolidationBanner(
            consolidation: context.read<Consolidation>(),
            walletId: wallet.key.id,
            isRefreshing: state.isRefreshing,
          ),
        ),
    coinsEntry: (context, wallet) => CoinsEntry(
      walletId: wallet.key.id,
      label: context.loc.walletButtonCoins,
      loadCoinSummary: widget.loadCoinSummary,
      syncCompletions: _syncCompletions,
      onOpen: (context, id) => widget.onOpenCoins(context, wallet.key),
    ),
    liquidDisclosure: (context, wallet) => BullDisclosureLink(
      label: context.loc.walletLiquidRiskDisclosureLabel,
      semanticLabel: context.loc.liquidRiskDisclosureSemanticLabel,
      title: context.loc.liquidRiskDisclosureTitle,
      body: context.loc.liquidRiskDisclosureBody,
      closeLabel: context.loc.closeDialogButton,
    ),
    history: (context, wallet) => const WalletDetailTxsList(sliver: true),
    receiveLabel: context.loc.walletButtonReceive,
    sendLabel: context.loc.walletButtonSend,
    onReceive: (target) => _openReceive(context, target),
    onSend: (key) => unlessSendingOff(
      context,
      () => SendNavigation.open(context, wallet: key),
      walletId: key.id,
    ),
  );
}

class _EmptyNetworkHome extends StatefulWidget {
  final NetworkWalletProvisioning Function() provisioning;

  const _EmptyNetworkHome({required this.provisioning});

  @override
  State<_EmptyNetworkHome> createState() => _EmptyNetworkHomeState();
}

class _EmptyNetworkHomeState extends State<_EmptyNetworkHome> {
  late final Stream<bool> _refreshing = locator<OverviewHomeController>()
      .refreshStates();

  @override
  Widget build(BuildContext context) => OnboardingFeature.emptyNetworkWallets(
    provisioning: widget.provisioning,
    refreshing: _refreshing,
    initiallyRefreshing: locator<OverviewHomeController>().value.isRefreshing,
    onMainnet: () => OnboardingNavigation.go(GoRouter.of(context)),
    onImport: () => OnboardingNavigation.openPhysicalRecovery(context),
    onRecoverEncryptedVault: () =>
        RecoverBullFeature.open(context, RecoverBullFlow.recoverVault),
    onReady: () => locator<OverviewHomeController>().refreshVisible(),
  );
}

@visibleForTesting
void openOverviewReceiveForTest(
  BuildContext context,
  OverviewReceiveTarget? target,
) => _openReceive(context, target);

void _openReceive(BuildContext context, OverviewReceiveTarget? target) {
  final usePa =
      target == null &&
      locator.isRegistered<PostApocalypse>() &&
      locator.isRegistered<PostApocalypseDefaultReceive>() &&
      locator<PostApocalypse>().activated.value &&
      locator<PostApocalypseDefaultReceive>().enabled.value;
  if (usePa) {
    unawaited(PostApocalypseNavigation.openReceive(context));
    return;
  }
  unawaited(
    unlessReceivingOff(
      context,
      () => ReceiveNavigation.open<void>(
        context,
        wallet: target == null
            ? null
            : ReceiveWallet(
                id: target.key.id,
                network: target.key.network,
                scriptType: target.scriptType,
                signsLocally: target.signsLocally,
              ),
      ),
      network: target?.key.network,
    ),
  );
}

WalletPickerCopy _pickerCopy(BuildContext context) => (
  defaultBitcoinTitle: context.loc.globalDefaultBitcoinWalletLabel,
  defaultLiquidTitle: context.loc.globalDefaultLiquidWalletLabel,
  bitcoinDescription: context.loc.walletTypeBitcoinNetwork,
  liquidDescription: context.loc.walletTypeLiquidAndLightning,
  remoteDescription: context.loc.walletTypeWatchSigner,
  watchOnlyDescription: context.loc.walletTypeWatchOnly,
  unavailableLabel: context.loc.walletLoadFailed,
  silentTitle: context.loc.walletSpTitle,
  silentDescription: context.loc.walletSpExperimental,
);

HomeWarningsCopy _warningsCopy(BuildContext context) => (
  bitcoinDown: context.loc.walletWarningElectrumBitcoinDown,
  liquidDown: context.loc.walletWarningElectrumLiquidDown,
  bothDown: context.loc.walletWarningElectrumBothDown,
  electrumAction: context.loc.walletWarningElectrumAction,
  tor: (
    title: context.loc.torSettingsExternalProxyUnavailable,
    description: context.loc.torSettingsExternalProxyUnavailableDescription,
  ),
  swap: (
    title: context.loc.walletWarningSwapServerUnreachable,
    description: context.loc.walletWarningSwapServerAction,
  ),
  balancesMayBeStale: context.loc.walletBalancesMayBeStale,
  loadFailed: context.loc.walletLoadFailed,
  cannotDeleteDefaultWallet: context.loc.walletDeletionErrorDefaultWallet,
  cannotDeleteWithOngoingSwaps: context.loc.walletDeletionErrorOngoingSwaps,
  walletNotFound: context.loc.walletDeletionErrorWalletNotFound,
  unexpected: context.loc.oopsSomethingWentWrong,
  retryHint: context.loc.walletLoadFailedRetryHint,
);
