import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages/signers/signer_action_layout.dart';
import 'package:material_ui/material_ui.dart'
    show Icon, PreferredSize, SelectableText, Size;

class LedgerActionView extends StatelessWidget {
  final SignerActionCopy copy;
  final IconData? icon;
  final bool initial;
  final bool discovering;
  final ({String label, String value})? address;
  final SignerWalletType? walletType;
  final VoidCallback? onBack;
  final SignerActionControl? primary;
  final SignerActionControl? permissions;
  final SignerActionControl? help;

  const LedgerActionView({
    super.key,
    required this.copy,
    required this.icon,
    required this.initial,
    required this.discovering,
    this.address,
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
    indicator: icon == null
        ? const SizedBox.shrink()
        : Icon(icon, size: initial ? 60 : 80, color: context.bull.primary),
    progress: PreferredSize(
      preferredSize: const Size.fromHeight(3),
      child: ExcludeSemantics(
        excluding: !discovering,
        child: BullFadingLinearProgress(
          trigger: discovering,
          backgroundColor: context.bull.background,
          foregroundColor: context.bull.primary,
        ),
      ),
    ),
    details: switch ((address, walletType)) {
      (final address?, _) => _LedgerAddress(
        label: address.label,
        value: address.value,
      ),
      (_, final type?) => SignerWalletTypeButton(walletType: type),
      _ => null,
    },
    primary: primary,
    permissions: permissions,
    help: help,
  );
}

class _LedgerAddress extends StatelessWidget {
  final String label;
  final String value;

  const _LedgerAddress({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      BullText(
        label,
        style: context.bullType.body,
        color: context.bull.textMuted,
      ),
      const Gap(8),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
          border: Border.all(color: context.bull.border),
        ),
        child: SelectableText(
          groupSignerAddress(value),
          style: context.bullType.subtitle,
        ),
      ),
    ],
  );
}
