import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import 'domain/post_apocalypse_failure.dart';
import 'home_card.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_feature.dart';
import 'post_apocalypse_l10n.dart';
import 'post_apocalypse_scaffold.dart';

/// Main page for the Post-Apocalypse wallet.
class PostApocalypseWalletView extends StatefulWidget {
  const PostApocalypseWalletView({
    super.key,
    required this.facade,
    this.onSend,
  });

  final PostApocalypse facade;
  final VoidCallback? onSend;

  @override
  State<PostApocalypseWalletView> createState() =>
      _PostApocalypseWalletViewState();
}

class _PostApocalypseWalletViewState extends State<PostApocalypseWalletView> {
  int? _balanceSat;
  List<HashcoverTx> _txs = const [];
  bool _loading = true;
  PostApocalypseFailure? _error;

  @override
  void initState() {
    super.initState();
    _balanceSat = rememberedPostApocalypseBalance(widget.facade);
    unawaited(_load(sync: false));
  }

  Future<void> _load({required bool sync}) async {
    final res = sync
        ? await widget.facade.syncedWallet()
        : await widget.facade.wallet();
    if (!mounted) return;
    if (res case Err(:final failure)) {
      setState(() {
        _loading = false;
        _error = failure;
      });
      return;
    }
    final opened = (res as Ok<HashcoverWallet, PostApocalypseFailure>).value;
    try {
      final bal = await opened.balance();
      final txs = await opened.transactions();
      final total = (bal.confirmedSat + bal.pendingSat).toInt();
      rememberPostApocalypseBalance(widget.facade, total);
      if (!mounted) return;
      setState(() {
        _balanceSat = total;
        _txs = txs;
        _loading = false;
        _error = null;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = const PostApocalypseStorageFailure();
      });
    }
  }

  Widget _actionBtn(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onPressed,
  ) => Expanded(
    child: BullButton.big(
      iconData: icon,
      label: label,
      iconFirst: true,
      onPressed: onPressed,
      bgColor: context.bull.actionButton,
      textColor: context.bull.onActionButton,
    ),
  );

  Widget _txRow(BuildContext context, HashcoverTx tx) {
    final l = context.paLoc;
    final colors = context.bull;
    final net = (tx.receivedSat - tx.sentSat).toInt();
    final confirmed = tx.confirmationHeight != null;
    final radius = BorderRadius.circular(context.bullShapes.card);
    final box = BoxDecoration(color: colors.surface, borderRadius: radius);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: box,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: box.copyWith(border: Border.all(color: colors.border)),
            child: Icon(
              net >= 0 ? Icons.arrow_downward : Icons.arrow_upward,
              color: colors.onSurface,
            ),
          ),
          const Gap(16),
          Expanded(
            child: Align(
              alignment: .centerStart,
              child: BullAmount.signedSats(
                net,
                style: context.bullType.body.copyWith(fontWeight: .w500),
              ),
            ),
          ),
          const Gap(8),
          BullTransactionStatusRow(
            label: confirmed ? l.confirmedStatus : l.pendingStatus,
            icon: confirmed ? Icons.check_circle_outline : Icons.schedule,
            iconColor: confirmed ? null : colors.textMuted,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.paLoc;
    final colors = context.bull;
    final error = _error;
    final onSend = widget.onSend;
    final cardRadius = BorderRadius.circular(context.bullShapes.card);

    return PostApocalypseScaffold(
      title: l.walletTitle,
      actionIcon: Icons.settings_outlined,
      actionTooltip: l.walletSettingsTitle,
      onAction: () => PostApocalypseNavigation.openSettings(context),
      body: BullPullableBody(
        onRefresh: () => _load(sync: true),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.list(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 24,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: cardRadius,
                    border: Border.all(color: colors.border),
                  ),
                  child: Center(
                    child: BullAmount.signedSats(
                      _balanceSat ?? 0,
                      style: context.bullType.headline.copyWith(
                        color: colors.onSurface,
                        fontWeight: .w600,
                      ),
                    ),
                  ),
                ),
                if (error != null) ...[
                  const Gap(12),
                  PostApocalypseErrorText(context.errText(error)),
                ],
                const Gap(24),
                if (_loading && _txs.isEmpty)
                  const Center(child: CircularProgressIndicator())
                else if (_txs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: BullText(
                      l.emptyTransactions,
                      style: context.bullType.body.copyWith(
                        color: colors.textMuted,
                      ),
                      textAlign: .center,
                    ),
                  )
                else
                  for (final tx in _txs) _txRow(context, tx),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: Row(
          children: [
            _actionBtn(
              context,
              Icons.arrow_downward,
              l.receiveButton,
              () async {
                await PostApocalypseNavigation.openReceive(context);
                if (mounted) unawaited(_load(sync: false));
              },
            ),
            if (onSend != null) ...[
              const Gap(BullSpacing.xxs),
              _actionBtn(context, Icons.arrow_upward, l.sendButton, onSend),
            ],
          ],
        ),
      ),
    );
  }
}
