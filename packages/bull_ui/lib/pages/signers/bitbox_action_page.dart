import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages/signers/signer_action_layout.dart';
import 'package:material_ui/material_ui.dart'
    show BoxShadow, Icon, Offset, SelectableText;

class BitBoxActionPage extends StatelessWidget {
  final SignerActionCopy copy;
  final IconData icon;
  final ({String label, String value, String instruction})? address;
  final ({String value, String instruction})? pairingCode;
  final SignerWalletType? walletType;
  final VoidCallback? onBack;
  final SignerActionControl? primary;
  final SignerActionControl? permissions;
  final SignerActionControl? help;

  const BitBoxActionPage({
    super.key,
    required this.copy,
    required this.icon,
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
    onBack: onBack,
    indicator: Icon(icon, size: 80, color: context.bull.primary),
    details: switch ((address, pairingCode, walletType)) {
      (final address?, _, _) => _BitBoxAddress(
        label: address.label,
        value: address.value,
        instruction: address.instruction,
      ),
      (_, final code?, _) => _PairingCode(
        value: code.value,
        instruction: code.instruction,
      ),
      (_, _, final type?) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SignerWalletTypeButton(walletType: type),
        ),
      ),
      _ => null,
    },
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
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(
            color: context.bull.primary.withValues(alpha: 0.3),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: context.bull.primary.withValues(alpha: 0.1),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: BullText(
          value,
          textAlign: .center,
          style: context.bullType.subtitle.copyWith(
            fontFamily: 'monospace',
            fontWeight: .bold,
            color: context.bull.primary,
            letterSpacing: 2,
          ),
        ),
      ),
      const Gap(20),
      BullText(
        instruction,
        textAlign: .center,
        color: context.bull.textMuted.withValues(alpha: 0.7),
        style: context.bullType.body,
      ),
    ],
  );
}

class _BitBoxAddress extends StatelessWidget {
  final String label;
  final String value;
  final String instruction;

  const _BitBoxAddress({
    required this.label,
    required this.value,
    required this.instruction,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      BullText(
        label,
        style: context.bullType.body,
        color: context.bull.textMuted.withValues(alpha: 0.8),
      ),
      const Gap(12),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(color: context.bull.border.withValues(alpha: 0.3)),
          boxShadow: [
            BoxShadow(
              color: context.bull.border.withValues(alpha: 0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: SelectableText(
          groupSignerAddress(value),
          style: context.bullType.subtitle.copyWith(
            fontFamily: 'monospace',
            color: context.bull.text,
            letterSpacing: 1,
          ),
          textAlign: .center,
        ),
      ),
      const Gap(12),
      BullText(
        instruction,
        style: context.bullType.label.copyWith(fontWeight: FontWeight.w400),
        color: context.bull.textMuted.withValues(alpha: 0.6),
        textAlign: .center,
      ),
    ],
  );
}
