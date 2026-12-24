import 'package:bull_ui/bull_ui.dart';

import 'signer_action_layout.dart'
    show
        SignerActionControl,
        SignerActionCopy,
        SignerActionLayout,
        SignerActionStage,
        SignerActionStatus,
        SignerAddressCard,
        SignerWalletTypeData;

/// One BitBox operation (`i-hw-bitbox`) on the shared signer layout, with the
/// pairing code to compare against the device.
class BitBoxActionPage extends StatelessWidget {
  final SignerActionCopy copy;
  final SignerActionStatus? status;
  final SignerActionStage stage;
  final ({String label, String value, String instruction})? address;
  final ({String value, String instruction})? pairingCode;
  final SignerWalletTypeData? walletType;
  final VoidCallback? onBack;
  final SignerActionControl? primary;
  final SignerActionControl? permissions;
  final SignerActionControl? help;

  const BitBoxActionPage({
    super.key,
    required this.copy,
    required this.stage,
    this.status,
    this.address,
    this.pairingCode,
    this.walletType,
    this.onBack,
    this.primary,
    this.permissions,
    this.help,
  });

  @override
  Widget build(BuildContext context) => SignerActionLayout(
    copy: copy,
    stage: stage,
    status: status,
    onBack: onBack,
    details: switch ((address, pairingCode)) {
      (final address?, _) => SignerAddressCard(
        label: address.label,
        value: address.value,
        instruction: address.instruction,
      ),
      (_, final code?) => _PairingCode(
        value: code.value,
        instruction: code.instruction,
      ),
      _ => null,
    },
    walletType: walletType,
    primary: primary,
    permissions: permissions,
    help: help,
  );
}

class _PairingCode extends StatelessWidget {
  final String value;
  final String instruction;

  const _PairingCode({required this.value, required this.instruction});

  @override
  Widget build(BuildContext context) {
    final type = context.bullType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(BullSpacing.page),
          decoration: BoxDecoration(
            color: context.bull.surfaceBright,
            borderRadius: BorderRadius.circular(context.bullShapes.card),
            border: Border.all(color: context.bull.outline),
          ),
          child: BullText(
            value,
            textAlign: TextAlign.center,
            style: type.subtitle.copyWith(
              fontFamily: type.mono.fontFamily,
              fontWeight: FontWeight.w700,
              letterSpacing: 2,
            ),
            color: context.bull.text,
          ),
        ),
        const Gap(BullSpacing.xs),
        BullText(
          instruction,
          textAlign: TextAlign.center,
          style: type.label,
          color: context.bull.textMuted,
        ),
      ],
    );
  }
}
