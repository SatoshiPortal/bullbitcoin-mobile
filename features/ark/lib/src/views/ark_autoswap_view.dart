import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart' show StreamBuilder;

import '../domain/ark_autoswap_settings.dart';
import '../presentation/ark_autoswap_cubit.dart';
import '../presentation/ark_failure_l10n.dart';

/// Edits the amounts, the fee limit and the receiving wallet. Nothing is stored before Save.
class ArkAutoswapView extends StatefulWidget {
  final ArkAutoswapCubit cubit;
  const ArkAutoswapView({super.key, required this.cubit});

  @override
  State<ArkAutoswapView> createState() => _ArkAutoswapViewState();
}

class _ArkAutoswapViewState extends State<ArkAutoswapView> {
  String? _trigger;
  String? _target;
  String? _maxFee;
  String? _walletId;

  @override
  Widget build(BuildContext context) => StreamBuilder<ArkAutoswapState>(
    stream: widget.cubit.stream,
    builder: (context, _) {
      final state = widget.cubit.state;
      final loc = arkLocalizationsOf(context);
      final saved = state.settings ?? const ArkAutoswapSettings(enabled: false);
      final trigger = _trigger ?? '${saved.triggerSats}';
      final target = _target ?? '${saved.targetSats}';
      final maxFee = _maxFee ?? _percent(saved.maxFeePercent);
      final walletId =
          _walletId ??
          saved.recipientWalletId ??
          state.wallets.where((wallet) => wallet.name == null).firstOrNull?.id;
      final edited = ArkAutoswapSettings(
        enabled: saved.enabled,
        triggerSats: int.tryParse(trigger) ?? 0,
        targetSats: int.tryParse(target) ?? 0,
        maxFeePercent: double.tryParse(maxFee.replaceAll(',', '.')) ?? 0,
        // Secure Bitcoin is stored as the default, not by its id.
        recipientWalletId:
            state.wallets.any(
              (wallet) => wallet.id == walletId && wallet.name == null,
            )
            ? null
            : walletId,
      );
      final violation = edited.violation;
      return ArkAutoswapPage(
        onBack: () => Navigator.pop(context),
        onWallet: state.saving ? null : (id) => setState(() => _walletId = id),
        onSave: !state.loaded || state.saving || violation != null
            ? null
            : () async {
                if (await widget.cubit.save(edited) && context.mounted) {
                  Navigator.pop(context);
                }
              },
        data: ArkAutoswapPageData(
          loading: !state.loaded && state.failure == null,
          failure: state.failure?.toTranslated(context),
          trigger: (
            value: trigger,
            error: violation == ArkAutoswapViolation.triggerTooLow
                ? loc.arkAutoswapTriggerTooLow
                : null,
            onChanged: (value) => setState(() => _trigger = value),
          ),
          target: (
            value: target,
            error: violation == ArkAutoswapViolation.targetTooLow
                ? loc.arkAutoswapTargetTooLow(
                    '${ArkAutoswapSettings.minimumTransferSats}',
                  )
                : null,
            onChanged: (value) => setState(() => _target = value),
          ),
          maxFee: (
            value: maxFee,
            error: violation == ArkAutoswapViolation.feeInvalid
                ? loc.arkAutoswapFeeInvalid(
                    _percent(ArkAutoswapSettings.maximumFeePercent),
                  )
                : null,
            onChanged: (value) => setState(() => _maxFee = value),
          ),
          wallets: state.wallets,
          walletId: walletId,
        ),
      );
    },
  );

  static String _percent(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';
}
