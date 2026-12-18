import 'dart:async';

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:coins/coins.dart';
import 'package:coins/src/coins_l10n.dart';
import 'package:primitives/primitives.dart';

/// Bitcoin wallet entry. The host must not mount this for Liquid wallets.
/// [syncCompletions] emits when the host's wallet sync finishes; reading the
/// summary never starts a network sync.
class CoinsEntry extends StatefulWidget {
  const CoinsEntry({
    super.key,
    required this.walletId,
    required this.label,
    required this.loadCoinSummary,
    required this.syncCompletions,
    required this.onOpen,
    this.fieldManual = false,
  });

  final String walletId;
  final String label;
  final Future<Result<CoinSummary, CoinsFailure>> Function(String walletId)
  loadCoinSummary;
  final Stream<void> syncCompletions;
  final Future<void> Function(BuildContext context, String walletId) onOpen;
  final bool fieldManual;

  @override
  State<CoinsEntry> createState() => _CoinsEntryState();
}

class _CoinsEntryState extends State<CoinsEntry> {
  CoinSummary? _summary;
  StreamSubscription<void>? _subscription;
  int _generation = 0;
  int _walletGeneration = 0;

  @override
  void initState() {
    super.initState();
    _subscribe();
    _reload();
  }

  void _subscribe() {
    _subscription = widget.syncCompletions.listen((_) => _reload());
  }

  @override
  void didUpdateWidget(covariant CoinsEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncCompletions != widget.syncCompletions) {
      _subscription?.cancel();
      _subscribe();
    }
    if (oldWidget.walletId != widget.walletId) {
      _walletGeneration++;
      _summary = null;
      _reload();
    }
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    final result = await widget.loadCoinSummary(widget.walletId);
    if (result case Ok(:final value)
        when mounted && generation == _generation) {
      setState(() => _summary = value);
    }
  }

  @override
  void dispose() {
    _generation++;
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    return CoinsEntryCard(
      label: widget.label,
      fieldManual: widget.fieldManual,
      subtitle: summary == null
          ? null
          : CoinsEntrySubtitle(
              utxoCount: summary.count,
              frozenSat: summary.frozenSat,
              fieldManual: widget.fieldManual,
            ),
      onOpen: () async {
        final walletId = widget.walletId;
        final walletGeneration = _walletGeneration;
        await widget.onOpen(context, walletId);
        if (mounted && _walletGeneration == walletGeneration) _reload();
      },
    );
  }
}

class CoinsEntrySubtitle extends StatelessWidget {
  const CoinsEntrySubtitle({
    super.key,
    required this.utxoCount,
    required this.frozenSat,
    this.fieldManual = false,
  });

  final int utxoCount;
  final BigInt frozenSat;
  final bool fieldManual;

  // Marks where the localized sentence puts the amount.
  static const _marker = '\u{E000}';

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final parts = loc.walletCoinsEntryFrozen(_marker).split(_marker);
    return CoinsEntrySubtitleText(
      count: fieldManual
          ? loc.coinsSummaryCoinsCount(utxoCount)
          : loc.walletCoinsEntryUtxoCount(utxoCount),
      frozenSat: frozenSat,
      frozenPrefix: parts.first,
      frozenSuffix: parts.length > 1 ? parts.last : '',
    );
  }
}
