import 'dart:async';

import 'package:atlas/frames/wallet_home/wallet_home_fixture.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmount,
        BullAmountScope,
        BullAmountSnapshot,
        BullButton,
        BullUiLocalizations,
        bullUiLocalizationsDelegates;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/overview.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

/// The wallet home (`home-wallet`, route `/wallet`) as a real frame.
///
/// This is the pipeline proof: [OverviewHomeScreen] on an
/// [OverviewHomeController] fed by [WalletHomeFixture], with the same slots
/// the composition root fills (header, warnings copy, wallet picker copy). The
/// route lives in a nested router so the screen's `GoRouter` lookups resolve,
/// and the nested app carries the atlas theme so light and dark both work.
class WalletHomeFrame extends StatefulWidget {
  const WalletHomeFrame({super.key});

  @override
  State<WalletHomeFrame> createState() => _WalletHomeFrameState();
}

class _WalletHomeFrameState extends State<WalletHomeFrame> {
  static const WalletPickerCopy _walletPickerCopy = (
    defaultBitcoinTitle: 'Bitcoin wallet',
    defaultLiquidTitle: 'Liquid wallet',
    bitcoinDescription: 'Default Bitcoin wallet',
    liquidDescription: 'Default Liquid wallet',
    remoteDescription: 'Remote signer',
    watchOnlyDescription: 'Watch-only',
    unavailableLabel: 'Balance unavailable',
    silentTitle: 'Silent Payments',
    silentDescription: 'Private payments',
  );

  static const HomeWarningsCopy _warningsCopy = (
    bitcoinDown: 'Bitcoin server unreachable',
    liquidDown: 'Liquid server unreachable',
    bothDown: 'Bitcoin and Liquid servers unreachable',
    electrumAction: 'Open Electrum settings',
    tor: (title: 'Tor is needed', description: 'Connect through the proxy.'),
    swap: (
      title: 'Swap server unreachable',
      description: 'Swaps may be delayed.',
    ),
    balancesMayBeStale: 'Balances may be stale',
    loadFailed: 'Some wallets could not be loaded',
    cannotDeleteDefaultWallet: 'A default wallet cannot be deleted',
    cannotDeleteWithOngoingSwaps:
        'A wallet with ongoing swaps cannot be deleted',
    walletNotFound: 'Wallet not found',
    unexpected: 'Something went wrong',
    retryHint: 'Pull to retry',
  );

  final _fixture = WalletHomeFixture();

  // Home asks the router only for its current location; the atlas has no route
  // table of its own. A bare router keeps those lookups working without
  // declaring a GoRoute the app's manifest would then have to cover.
  late final GoRouter _router = GoRouter(routes: const <RouteBase>[]);

  @override
  void dispose() {
    _router.dispose();
    unawaited(_fixture.close());
    super.dispose();
  }

  Widget _screen() => OverviewHomeScreen(
    controller: _fixture.controller,
    homePath: '/wallet',
    header: _header,
    announcements: const SizedBox.shrink(),
    consolidation: const SizedBox.shrink(),
    empty: null,
    backupWarning: const SizedBox.shrink(),
    ark: (_, _) => const SizedBox.shrink(),
    bottomActions: _bottomActions,
    walletPickerCopy: _walletPickerCopy,
    warningsCopy: _warningsCopy,
    // The frame is a snapshot: selecting a wallet or a warning has nowhere to go.
    onOpenWallet: (_) {},
    onOpenWarning: (_) {},
    onOpenSilent: null,
  );

  /// A stand-in for the composition root's header: same background height and
  /// the same balance rendering, without the artwork, quick actions and chart.
  Widget _header(
    BuildContext context, {
    required int? totalSat,
    required bool isLoading,
    required bool? hideAmounts,
  }) {
    final theme = Theme.of(context);
    final colors = context.appColors;
    final onPrimary = colors.onPrimary;
    return Container(
      height: WalletHomeTopSection.minBackgroundHeight(context),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary, colors.homeHeaderBackground],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined, color: onPrimary),
              const SizedBox(width: 8),
              Text(
                'Wallet home',
                style: theme.textTheme.labelLarge?.copyWith(color: onPrimary),
              ),
              const Spacer(),
              Text(
                'atlas fixture',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: onPrimary.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
          const Spacer(),
          Text(
            'Total balance',
            style: theme.textTheme.labelSmall?.copyWith(
              color: onPrimary.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 4),
          if (totalSat case final total?)
            BullAmount.signedSats(
              total,
              interactive: false,
              style: theme.textTheme.headlineMedium?.copyWith(
                color: onPrimary,
                fontWeight: FontWeight.w600,
              ),
            )
          else
            Text(
              '—',
              style: theme.textTheme.headlineMedium?.copyWith(
                color: onPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          const SizedBox(height: 2),
          Text(
            'Bitcoin + Liquid · fixture balances',
            style: theme.textTheme.labelSmall?.copyWith(
              color: onPrimary.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget get _bottomActions => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 13),
    child: Row(
      children: [
        Expanded(
          // The frame is a snapshot: the buttons do not navigate.
          child: BullButton.secondary(label: 'Receive', onPressed: () {}),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: BullButton.primary(label: 'Send', onPressed: () {}),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: Theme.of(context),
      locale: const Locale('en'),
      localizationsDelegates: bullUiLocalizationsDelegates,
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: InheritedGoRouter(goRouter: _router, child: _screen()),
      builder: (context, child) => BullAmountScope(
        snapshot: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: false,
          isReady: true,
          defaultCurrencyCode: 'CAD',
        ),
        writeUnit: (_) async => true,
        writeInputMode: (_) async => true,
        child: MultiBlocProvider(
          providers: [
            BitcoinPriceFixture.prices(
              amountDisplay: (
                bitcoinUnit: BitcoinUnit.sats,
                hideAmounts: false,
                currencyCode: 'CAD',
              ),
              currency: 'CAD',
              bitcoinPrice: 125000,
              availableCurrencies: const ['CAD', 'USD'],
            ),
          ],
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}
