import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:hashcover/hashcover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import 'post_apocalypse.dart';
import 'post_apocalypse_backup_source.dart';
import 'post_apocalypse_l10n.dart';

typedef _TakeoverTarget = ({BitcoinNetwork network, HashcoverWallet wallet});

Future<bool?> _showConfirmSheet(BuildContext context) {
  final l10n = context.paLoc;
  return BullBottomSheet.show<bool>(
    context: context,
    child: Builder(
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              Semantics(
                header: true,
                namesRoute: true,
                child: BullText(
                  l10n.useThisPhoneConfirmTitle,
                  style: ctx.bullType.subtitle.copyWith(fontWeight: .bold),
                  color: ctx.bull.onSurface,
                ),
              ),
              const Gap(16),
              BullText(l10n.useThisPhoneConfirmBody, role: .body),
              const Gap(24),
              Row(
                children: [
                  Expanded(
                    child: BullButton.secondary(
                      label: l10n.cancelButton,
                      wrapLabel: true,
                      onPressed: () => Navigator.of(ctx).pop(false),
                    ),
                  ),
                  const Gap(12),
                  Expanded(
                    child: BullButton.primary(
                      label: l10n.useThisPhoneConfirmButton,
                      wrapLabel: true,
                      onPressed: () => Navigator.of(ctx).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Settings row shown when another phone holds stateful signing for this wallet.
class LowerFeesTakeoverRow extends StatefulWidget {
  const LowerFeesTakeoverRow({
    super.key,
    required this.facade,
    required this.source,
    required this.activeEnvironment,
  });

  final PostApocalypse facade;
  final PostApocalypseBackupSource source;
  final ActiveEnvironmentReader activeEnvironment;

  @override
  State<LowerFeesTakeoverRow> createState() => _LowerFeesTakeoverRowState();
}

class _LowerFeesTakeoverRowState extends State<LowerFeesTakeoverRow> {
  _TakeoverTarget? _target;
  bool _busy = false;
  int _token = 0;
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.source.changes.listen((_) => unawaited(_refresh()));
    unawaited(_refresh());
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _refresh() async {
    final token = ++_token;
    final target = await _resolve();
    if (mounted && token == _token) setState(() => _target = target);
  }

  Future<_TakeoverTarget?> _resolve() async {
    final env = await widget.activeEnvironment.readActiveEnvironment();
    if (env case Ok(:final value)) {
      try {
        final net = value.bitcoinNetwork;
        final stored = await widget.source.stored(net);
        if (stored == null || stored.holder == await widget.source.phoneId()) {
          return null;
        }
        if (await widget.facade.wallet() case Ok(value: final w)) {
          if (await w.shrincsPublicKeyHex() == stored.key) {
            return (network: net, wallet: w);
          }
        }
      } on Exception {
        return null;
      }
    }
    return null;
  }

  Future<void> _onTap(BuildContext context, _TakeoverTarget target) async {
    if (_busy || await _showConfirmSheet(context) != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.source.takeOver(target.network, target.wallet);
      if (!mounted) return;
      _token++;
      setState(() => _target = null);
    } on Exception {
      if (mounted) unawaited(_refresh());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    if (target == null) return const SizedBox.shrink();
    return BullSettingsEntryItem(
      icon: Icons.smartphone,
      title: context.paLoc.useThisPhoneTitle,
      onTap: _busy ? null : () => _onTap(context, target),
    );
  }
}
