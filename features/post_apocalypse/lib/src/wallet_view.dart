import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:hashcover/hashcover.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart'
    show IconButton, MemoryImage, Size, Theme, ValueListenableBuilder;
import 'package:primitives/primitives.dart';

import 'domain/post_apocalypse_failure.dart';
import 'home_card.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_default_receive.dart';
import 'post_apocalypse_feature.dart';
import 'post_apocalypse_l10n.dart';

const _pendingDayKey = 8640000000000000;
final _fallbackBackground = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
  ),
);

/// Main page for the Post-Apocalypse wallet.
class PostApocalypseWalletView extends StatefulWidget {
  const PostApocalypseWalletView({
    super.key,
    required this.facade,
    required this.defaultReceive,
    this.apocalypse,
    this.onSend,
    this.onMoveIn,
    this.balanceCard,
    this.settingsIcon,
  });

  final PostApocalypse facade;
  final PostApocalypseDefaultReceive defaultReceive;
  final Apocalypse? apocalypse;
  final Future<void> Function()? onSend;
  final VoidCallback? onMoveIn;
  final WalletDetailBalanceCard Function(
    BuildContext context,
    BigInt? balanceSat,
    bool isSyncing,
  )?
  balanceCard;
  final Widget Function(BuildContext context)? settingsIcon;

  @override
  State<PostApocalypseWalletView> createState() =>
      _PostApocalypseWalletViewState();
}

class _PostApocalypseWalletViewState extends State<PostApocalypseWalletView> {
  int? _balanceSat;
  List<HashcoverTx> _txs = const [];
  bool _loading = true;
  bool _syncing = false;
  PostApocalypseFailure? _error;
  Future<void>? _syncInFlight;
  bool _syncQuiet = true;
  bool _anotherPhoneSigned = false;

  bool get _isSyncing => _loading || _syncing;

  @override
  void initState() {
    super.initState();
    _balanceSat = rememberedPostApocalypseBalance(widget.facade);
    unawaited(_open());
  }

  Future<void> _open() async {
    await _load(sync: false);
    if (mounted) unawaited(_sync(quiet: true));
  }

  Future<void> _sync({bool quiet = false}) {
    if (!quiet) _syncQuiet = false;
    if (_syncInFlight case final inFlight?) return inFlight;
    _syncQuiet = quiet;
    setState(() => _syncing = true);
    return _syncInFlight = _load(sync: true).whenComplete(() {
      _syncInFlight = null;
      if (mounted) setState(() => _syncing = false);
    });
  }

  void _setError(PostApocalypseFailure failure, {required bool sync}) {
    final show = !sync || !_syncQuiet || (_balanceSat == null && _txs.isEmpty);
    setState(() {
      _loading = false;
      if (show) _error = failure;
    });
  }

  Future<void> _refreshAnotherPhoneSigned() async {
    final signed = await widget.facade.anotherPhoneSigned();
    if (mounted && _anotherPhoneSigned != signed) {
      setState(() => _anotherPhoneSigned = signed);
    }
  }

  Future<void> _load({required bool sync}) async {
    final res = sync
        ? await widget.facade.syncedWallet()
        : await widget.facade.wallet();
    if (!mounted) return;
    if (res case Err(:final failure)) {
      _setError(failure, sync: sync);
      unawaited(_refreshAnotherPhoneSigned());
      return;
    }
    final opened = (res as Ok<HashcoverWallet, PostApocalypseFailure>).value;
    try {
      final bal = await opened.balance();
      final txs = await opened.transactions();
      final total = (bal.confirmedSat + bal.pendingSat).toInt();
      rememberPostApocalypseBalance(widget.facade, total);
      final anotherPhoneSigned = await widget.facade.anotherPhoneSigned();
      if (!mounted) return;
      setState(() {
        _balanceSat = total;
        _txs = txs;
        _anotherPhoneSigned = anotherPhoneSigned;
        _loading = false;
        _error = null;
      });
    } on Exception {
      if (!mounted) return;
      _setError(const PostApocalypseStorageFailure(), sync: sync);
    }
  }

  Future<void> _handleReceive(BuildContext context) async {
    await PostApocalypseNavigation.openReceive(context);
    if (mounted) unawaited(_load(sync: false));
  }

  Future<void> _handleSend(Future<void> Function() onSend) async {
    await onSend();
    if (mounted) {
      unawaited(_refreshAnotherPhoneSigned());
      unawaited(_sync(quiet: true));
    }
  }

  WalletDetailBalanceCard _fallbackBalanceCard(
    BuildContext context,
    int? balanceSat,
  ) => WalletDetailBalanceCard.localBitcoin(
    background: _fallbackBackground,
    balanceText: WalletDetailBalanceAmount(balanceSat: balanceSat ?? 0),
    fiatBalance: const SizedBox.shrink(),
    syncingIndicator: BullFadingLinearProgress(
      trigger: _isSyncing,
      height: 3,
      backgroundColor: Theme.of(context).colorScheme.secondary,
      foregroundColor: Theme.of(context).colorScheme.primary,
    ),
  );

  Widget _apocalypseButton(BuildContext context, VoidCallback onMoveIn) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: BullButton.primary(
          iconData: BullIcons.warningAmber,
          iconFirst: true,
          label: context.paLoc.apocalypseButton,
          onPressed: onMoveIn,
        ),
      );

  Widget _buildBalanceCard(BuildContext context) {
    final bal = _balanceSat;
    final card = switch (widget.balanceCard) {
      final buildCard? => buildCard(
        context,
        bal == null ? null : BigInt.from(bal),
        _isSyncing,
      ),
      null => _fallbackBalanceCard(context, bal),
    };
    Widget buildColumn(bool eccOff) {
      final onMoveIn = widget.onMoveIn;
      if (!eccOff && !_anotherPhoneSigned && onMoveIn == null) return card;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          card,
          if (eccOff)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Localizations.override(
                context: context,
                delegates: const [apocalypseLocalizationsDelegate],
                child: const EccSpendsDisabledNote(),
              ),
            ),
          if (_anotherPhoneSigned)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: _AnotherPhonePaidNote(
                title: context.paLoc.anotherPhonePaidTitle,
                body: context.paLoc.anotherPhonePaidBody,
              ),
            ),
          if (onMoveIn != null) _apocalypseButton(context, onMoveIn),
        ],
      );
    }

    final apoc = widget.apocalypse;
    if (apoc == null) return buildColumn(false);
    return ValueListenableBuilder<ApocalypseState>(
      valueListenable: apoc.state,
      builder: (context, apocState, _) => buildColumn(apocState.active),
    );
  }

  Widget _txRow(BuildContext context, HashcoverTx tx) {
    final l = context.paLoc;
    final isIncoming = _isIncoming(tx);
    final confirmed =
        tx.confirmationHeight != null || tx.confirmationTime != null;
    final confirmedAt = _confirmedAt(tx);
    final status = confirmed
        ? TransactionHistoryStatusData(
            confirmedAt == null
                ? l.confirmedStatus
                : bullTimeAgo(context, confirmedAt),
            icon: BullIcons.checkCircle,
            stateLabel: l.confirmedStatus,
          )
        : TransactionHistoryStatusData(l.pendingStatus, mutedIcon: true);

    return TransactionHistoryRow(
      TransactionHistoryRowData(
        key: ValueKey(tx.txid),
        direction: isIncoming
            ? TransactionHistoryDirection.incoming
            : TransactionHistoryDirection.outgoing,
        networkColor: context.bull.onTertiary,
        networkLabel: BullUiLocalizations.of(context).amountBitcoin,
        amount: BullAmount.signedSats(
          _displayAmountSat(tx),
          interactive: true,
          style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
        ),
        status: status,
        onTap: () => unawaited(_openDetails(context, tx)),
      ),
    );
  }

  Future<void> _openDetails(BuildContext context, HashcoverTx tx) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (routeContext) => Localizations.override(
            context: routeContext,
            delegates: const [postApocalypseLocalizationsDelegate],
            child: _PostApocalypseTransactionDetails(tx: tx),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = context.paLoc;
    final error = _error;
    final onSend = widget.onSend;

    return WalletDetailPage(
      wallet: (
        name: l.walletTitle,
        balanceSat: _balanceSat,
        isLoading: _balanceSat == null && _isSyncing,
        isLiquid: false,
        watchOnly: false,
      ),
      settings: IconButton(
        tooltip: l.walletSettingsTitle,
        onPressed: () => PostApocalypseNavigation.openSettings(context),
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          padding: const EdgeInsets.all(12),
        ),
        icon:
            widget.settingsIcon?.call(context) ??
            const BullIcon(BullIcons.settings),
      ),
      unavailableMessage: l.walletLoadFailed,
      onRefresh: (_) => _sync(),
      balanceCard: _buildBalanceCard,
      consolidation: (_) => const SizedBox.shrink(),
      coinsEntry: (_) => const SizedBox.shrink(),
      liquidDisclosure: (_) => const SizedBox.shrink(),
      history: (_) => BullTransactionsByDayList<HashcoverTx>(
        sliver: true,
        itemsByDay: _loading && _txs.isEmpty ? null : _groupByDay(_txs),
        itemBuilder: _txRow,
        loadingMessage: l.transactionListLoadingTransactions,
        pendingLabel: l.pendingStatus,
        todayLabel: l.transactionListToday,
        yesterdayLabel: l.transactionListYesterday,
        emptyMessage: l.emptyTransactions,
        errorMessage: error == null ? null : context.errText(error),
      ),
      receiveLabel: l.receiveButton,
      sendLabel: l.sendButton,
      onReceive: () => unawaited(_handleReceive(context)),
      onSend: onSend == null ? null : () => unawaited(_handleSend(onSend)),
    );
  }
}

bool _isIncoming(HashcoverTx tx) =>
    tx.receivedSat > tx.sentSat || tx.sentSat == BigInt.zero;

int _displayAmountSat(HashcoverTx tx) {
  if (_isIncoming(tx)) return (tx.receivedSat - tx.sentSat).toInt();
  final netOut = tx.sentSat - tx.receivedSat;
  final fee = tx.feeSat ?? BigInt.zero;
  final paid = netOut - fee;
  return (paid > BigInt.zero ? paid : netOut).toInt();
}

DateTime? _confirmedAt(HashcoverTx tx) => switch (tx.confirmationTime) {
  final secs? => DateTime.fromMillisecondsSinceEpoch(secs.toInt() * 1000),
  null => null,
};

Map<int, List<HashcoverTx>> _groupByDay(List<HashcoverTx> txs) {
  final grouped = <int, List<HashcoverTx>>{};
  for (final tx in txs) {
    final time = _confirmedAt(tx);
    final day = time == null
        ? _pendingDayKey
        : DateTime(time.year, time.month, time.day).millisecondsSinceEpoch;
    grouped.putIfAbsent(day, () => []).add(tx);
  }
  for (final dayTxs in grouped.values) {
    dayTxs.sort((a, b) {
      final aTime = _confirmedAt(a) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = _confirmedAt(b) ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
  }
  final sorted = SplayTreeMap<int, List<HashcoverTx>>.from(
    grouped,
    (a, b) => b.compareTo(a),
  );
  return LinkedHashMap<int, List<HashcoverTx>>.from(sorted);
}

class _PostApocalypseTransactionDetails extends StatelessWidget {
  const _PostApocalypseTransactionDetails({required this.tx});

  final HashcoverTx tx;

  @override
  Widget build(BuildContext context) {
    final l = context.paLoc;
    final bullLoc = BullUiLocalizations.of(context);
    final isIncoming = _isIncoming(tx);
    final amountSat = _displayAmountSat(tx);
    final confirmed =
        tx.confirmationHeight != null || tx.confirmationTime != null;
    final confirmedAt = _confirmedAt(tx);
    final dateTime = DateFormat.yMMMd(bullDateLocale(context)).add_jm();
    void close() => Navigator.of(context).pop();

    return TransactionDetailsPage(
      showingStatus: false,
      onClose: close,
      details: BullTransactionDetailsPage(
        title: l.transactionDetailTitle,
        isLoading: false,
        isIncoming: isIncoming,
        onClose: close,
        status: BullText(
          isIncoming ? bullLoc.paymentTitleReceive : bullLoc.paymentTitleSend,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        amount: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            BullAmount.signedSats(
              amountSat,
              interactive: true,
              style: context.bullType.headline.copyWith(
                color: context.bull.secondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        details: TransactionDetailsRows(
          rows: [
            TransactionDetailsRow(
              label: l.transactionIdLabel,
              copyValue: tx.txid,
              copiedMessage: l.copiedMessage,
              valueWidget: TransactionDetailsId(
                id: tx.txid,
                title: l.transactionIdLabel,
                copyLabel: l.viewerTapToCopy,
                copiedMessage: l.copiedMessage,
                openUrl: (_) async {},
              ),
            ),
            TransactionDetailsRow(
              label: isIncoming
                  ? l.transactionDetailLabelAmountReceived
                  : l.transactionDetailLabelAmountSent,
              sats: amountSat,
            ),
            if (tx.feeSat case final fee? when !isIncoming)
              TransactionDetailsRow(
                label: l.transactionDetailLabelTransactionFee,
                sats: fee.toInt(),
              ),
            TransactionDetailsRow(
              label: l.statusLabel,
              value: confirmed ? l.confirmedStatus : l.pendingStatus,
            ),
            if (confirmedAt != null)
              TransactionDetailsRow(
                label: l.transactionDetailLabelConfirmationTime,
                value: dateTime.format(confirmedAt),
              ),
          ],
        ),
      ),
    );
  }
}

class _AnotherPhonePaidNote extends StatelessWidget {
  const _AnotherPhonePaidNote({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(
          vertical: BullSpacing.sm,
          horizontal: 14,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(color: colors.outline),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ApocalypseAtomIcon(size: 18, color: colors.primary),
            const Gap(BullSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  const Gap(BullSpacing.xxs),
                  Text(
                    body,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
