import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullSpacing;
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import 'post_apocalypse.dart';
import 'post_apocalypse_feature.dart';
import 'post_apocalypse_l10n.dart';

final Expando<int> _balanceCache = Expando<int>();

/// Reads or updates the last known balance (in sats) for [facade].
int? rememberedPostApocalypseBalance(PostApocalypse facade) =>
    facade.balanceSat.value ?? _balanceCache[facade];

void rememberPostApocalypseBalance(PostApocalypse facade, int? balanceSat) {
  if (facade case final PostApocalypseCapability cap) {
    cap.rememberBalance(balanceSat);
    return;
  }
  _balanceCache[facade] = balanceSat;
  if (facade.balanceSat case final ValueNotifier<int?> notifier) {
    notifier.value = facade.activated.value ? balanceSat : null;
  }
}

/// Home summary card for the Post-Apocalypse wallet, shown only while activated.
class PostApocalypseHomeCard extends StatefulWidget {
  const PostApocalypseHomeCard({
    super.key,
    required this.facade,
    required this.refresh,
    this.fiatBuilder,
  });

  final PostApocalypse facade;
  final int refresh;
  final WalletCardFiatBuilder? Function(int balanceSat)? fiatBuilder;

  @override
  State<PostApocalypseHomeCard> createState() => _PostApocalypseHomeCardState();
}

class _PostApocalypseHomeCardState extends State<PostApocalypseHomeCard> {
  bool _syncing = false;
  int _syncToken = 0;

  @override
  void initState() {
    super.initState();
    widget.facade.activated.addListener(_onActivatedChanged);
    widget.facade.balanceSat.addListener(_onBalanceChanged);
    if (widget.facade.activated.value) _startSync(initial: true);
  }

  @override
  void didUpdateWidget(covariant PostApocalypseHomeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.facade != widget.facade) {
      oldWidget.facade.activated.removeListener(_onActivatedChanged);
      oldWidget.facade.balanceSat.removeListener(_onBalanceChanged);
      widget.facade.activated.addListener(_onActivatedChanged);
      widget.facade.balanceSat.addListener(_onBalanceChanged);
      _syncToken++;
      _syncing = false;
      if (widget.facade.activated.value) _startSync();
    } else if (widget.facade.activated.value &&
        widget.refresh != oldWidget.refresh) {
      _startSync();
    }
  }

  @override
  void dispose() {
    widget.facade.activated.removeListener(_onActivatedChanged);
    widget.facade.balanceSat.removeListener(_onBalanceChanged);
    super.dispose();
  }

  void _onBalanceChanged() {
    if (mounted) setState(() {});
  }

  void _onActivatedChanged() {
    if (!widget.facade.activated.value) {
      _syncToken++;
      rememberPostApocalypseBalance(widget.facade, null);
      if (mounted) setState(() => _syncing = false);
      return;
    }
    _startSync();
  }

  void _startSync({bool initial = false}) {
    if (initial || !mounted) {
      _syncing = true;
    } else if (!_syncing) {
      setState(() => _syncing = true);
    }
    unawaited(_sync());
  }

  Future<void> _sync() async {
    final facade = widget.facade;
    final token = ++_syncToken;
    final result = await facade.syncedWallet();
    if (!mounted || token != _syncToken || !facade.activated.value) return;

    int? next;
    if (result case Ok(:final value)) {
      try {
        final bal = await value.balance();
        next = (bal.confirmedSat + bal.pendingSat).toInt();
      } on Exception {
        next = null;
      }
    }
    if (!mounted || token != _syncToken || !facade.activated.value) return;
    if (next != null) rememberPostApocalypseBalance(facade, next);
    setState(() => _syncing = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.facade.activated.value) return const SizedBox.shrink();
    final balanceSat = rememberedPostApocalypseBalance(widget.facade) ?? 0;
    return Localizations.override(
      context: context,
      delegates: const [postApocalypseLocalizationsDelegate],
      child: Builder(
        builder: (context) {
          final l = context.paLoc;
          final card = WalletCard(
            tagColor: context.appColors.bitcoinOrange,
            title: l.walletTitle,
            description: l.walletDescription,
            balanceSat: balanceSat,
            isSyncing: _syncing,
            fiat: widget.fiatBuilder?.call(balanceSat),
            onTap: () async {
              await PostApocalypseNavigation.openWallet(context);
              if (mounted && widget.facade.activated.value) _startSync();
            },
          );
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.sm),
            child: card,
          );
        },
      ),
    );
  }
}
