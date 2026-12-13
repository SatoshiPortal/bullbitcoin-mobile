import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:sync/sync.dart' show WalletKey;

import '../domain/overview_detail_controller.dart';
import '../presentation/overview_home_state.dart';
import '../widgets/overview_wallet_buttons.dart';

typedef OverviewDetailSlot = Widget Function(
  BuildContext,
  OverviewDetailWallet,
);

/// Composes the selected catalogue wallet with its owners' presentation slots.
class OverviewSelectedWalletDetail extends StatelessWidget {
  const OverviewSelectedWalletDetail({
    super.key,
    required this.controller,
    required this.defaultBitcoinLabel,
    required this.defaultLiquidLabel,
    required this.unavailableMessage,
    required this.settings,
    this.home,
    required this.scopeWalletHistory,
    required this.refreshPrice,
    required this.refreshWalletHistory,
    required this.balanceCard,
    this.notice,
    required this.consolidation,
    required this.coinsEntry,
    required this.liquidDisclosure,
    required this.history,
    required this.receiveLabel,
    required this.sendLabel,
    required this.onReceive,
    required this.onSend,
  });

  final OverviewDetailController controller;
  final String defaultBitcoinLabel;
  final String defaultLiquidLabel;
  final String unavailableMessage;
  final Widget settings;

  /// Home's state, used only to tell a wallet being synced from a failure.
  final ValueListenable<OverviewHomeState>? home;
  final Widget Function(String walletId, Widget child) scopeWalletHistory;
  final Future<void> Function(BuildContext) refreshPrice;
  final Future<void> Function(BuildContext) refreshWalletHistory;
  final OverviewDetailSlot balanceCard;
  final OverviewDetailSlot? notice;
  final OverviewDetailSlot consolidation;
  final OverviewDetailSlot coinsEntry;
  final OverviewDetailSlot liquidDisclosure;
  final OverviewDetailSlot history;
  final String receiveLabel;
  final String sendLabel;
  final void Function(OverviewReceiveTarget target) onReceive;
  final void Function(WalletKey key) onSend;

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<OverviewDetailWallet?>(
    valueListenable: controller,
    builder: (context, wallet, _) => ValueListenableBuilder<OverviewHomeState?>(
      valueListenable: home ?? _noHome,
      builder: (context, state, _) {
        final liquid = wallet?.key.network is LiquidNetwork;
        final name = wallet == null
            ? ''
            : wallet.isDefault
            ? (liquid ? defaultLiquidLabel : defaultBitcoinLabel)
            : wallet.label ?? wallet.origin;
        return WalletDetailPage(
          wallet: (
            name: name,
            balanceSat: wallet?.balanceSat?.toInt(),
            // A syncing wallet has no readable balance yet: loading, not failed.
            isLoading:
                wallet == null ||
                (wallet.balanceSat == null && _isSyncing(wallet, state)),
            isLiquid: liquid,
            watchOnly: wallet?.signer == WalletSigner.none,
          ),
          settings: settings,
          unavailableMessage: unavailableMessage,
          scopeHistory: (child) =>
              scopeWalletHistory(controller.walletId, child),
          onRefresh: (context) async {
            unawaited(refreshPrice(context));
            await refreshWalletHistory(context);
          },
          balanceCard: (context) => wallet == null
              ? const SizedBox.shrink()
              : switch (notice) {
                  final buildNotice? => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      balanceCard(context, wallet),
                      buildNotice(context, wallet),
                    ],
                  ),
                  null => balanceCard(context, wallet),
                },
          consolidation: (context) => wallet == null
              ? const SizedBox.shrink()
              : consolidation(context, wallet),
          coinsEntry: (context) => wallet == null || liquid
              ? const SizedBox.shrink()
              : coinsEntry(context, wallet),
          liquidDisclosure: (context) => wallet == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: liquidDisclosure(context, wallet),
                ),
          history: (context) => wallet == null
              ? const SliverToBoxAdapter()
              : history(context, wallet),
          receiveLabel: receiveLabel,
          sendLabel: sendLabel,
          onReceive: wallet == null
              ? null
              : () {
                  if (!context.mounted || !wallet.isCurrent) return;
                  onReceive((
                    key: wallet.key,
                    scriptType: wallet.scriptType,
                    signsLocally: wallet.signer == WalletSigner.local,
                  ));
                },
          onSend: wallet == null || wallet.signer == WalletSigner.none
              ? null
              : () {
                  if (context.mounted && wallet.isCurrent) onSend(wallet.key);
                },
        );
      },
    ),
  );

  static bool _isSyncing(
    OverviewDetailWallet wallet,
    OverviewHomeState? state,
  ) =>
      state != null &&
      state.rows.any((row) => row.selection.key == wallet.key && row.isSyncing);
}

final ValueNotifier<OverviewHomeState?> _noHome = ValueNotifier(null);
