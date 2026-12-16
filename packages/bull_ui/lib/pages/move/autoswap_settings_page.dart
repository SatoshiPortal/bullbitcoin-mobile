import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show Image, ImageProvider, ScrollViewKeyboardDismissBehavior;

typedef AutoSwapEditorField = ({
  String label,
  String description,
  String? value,
  String unit,
  String? error,
  VoidCallback? onToggleUnit,
  ValueChanged<String> onChanged,
});

typedef AutoSwapEditorWallet = ({
  String label,
  String hint,
  String description,
  List<({String id, String label})> wallets,
  String? selectedId,
  ImageProvider? icon,
  ValueChanged<String> onChanged,
});

class AutoSwapSettingsPage extends StatelessWidget {
  final String title;
  final String doneLabel;
  final VoidCallback onBack;
  final bool loading;
  final bool ready;
  final String? error;
  final AutoSwapEditorField targetBalance;
  final AutoSwapEditorField triggerBalance;
  final AutoSwapEditorField maximumFee;
  final AutoSwapEditorWallet wallet;

  const AutoSwapSettingsPage({
    super.key,
    required this.title,
    required this.doneLabel,
    required this.onBack,
    required this.loading,
    required this.ready,
    this.error,
    required this.targetBalance,
    required this.triggerBalance,
    required this.maximumFee,
    required this.wallet,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    progress: BullFadingLinearProgress(
      height: 3,
      trigger: loading,
      backgroundColor: context.bull.surface,
      foregroundColor: context.bull.primary,
    ),
    scrollable: false,
    body: BullKeyboardActions(
      doneText: doneLabel,
      disableScroll: true,
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            if (error case final message?)
              BullInfoCard(
                description: message,
                tagColor: context.bull.error,
                bgColor: context.bull.errorContainer,
              ),
            if (ready && !loading) ...[
              const Gap(BullSpacing.md),
              _EditorField(targetBalance),
              const Gap(BullSpacing.md),
              _EditorField(triggerBalance),
              const Gap(BullSpacing.md),
              _EditorField(maximumFee),
              const Gap(BullSpacing.md),
              _WalletField(wallet),
            ],
            const Gap(BullSpacing.lg),
          ],
        ),
      ),
    ),
  );
}

class _EditorField extends StatelessWidget {
  final AutoSwapEditorField field;

  const _EditorField(this.field);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      BullText(field.label, role: .body),
      const Gap(BullSpacing.xs),
      BullInputText(
        value: field.value ?? '',
        semanticLabel: field.label,
        onlyNumbers: true,
        suffixText: field.onToggleUnit == null ? field.unit : null,
        rightIcon: field.onToggleUnit == null
            ? null
            : BullInlineTextButton(
                onPressed: field.onToggleUnit,
                child: BullText(field.unit, role: .label),
              ),
        onChanged: field.onChanged,
      ),
      if (field.error case final message?) ...[
        const Gap(BullSpacing.xs),
        BullText(message, role: .label, color: context.bull.error),
      ],
      const Gap(BullSpacing.xxs),
      BullText(
        field.description,
        role: .caption,
        color: context.bull.textMuted,
      ),
    ],
  );
}

class _WalletField extends StatelessWidget {
  final AutoSwapEditorWallet field;

  const _WalletField(this.field);

  @override
  Widget build(BuildContext context) {
    final icon = field.icon;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        BullText(field.label, role: .body),
        const Gap(BullSpacing.xs),
        MergeSemantics(
          child: Semantics(
            label: field.label,
            child: BullDropdown<String>(
              items: [
                for (final wallet in field.wallets)
                  BullPickerItem(
                    value: wallet.id,
                    label: wallet.label,
                    leading: icon == null
                        ? null
                        : Image(image: icon, width: 20, height: 20),
                  ),
              ],
              value: field.selectedId,
              hint: field.hint,
              onChanged: field.wallets.isEmpty ? null : field.onChanged,
            ),
          ),
        ),
        const Gap(BullSpacing.xxs),
        BullText(
          field.description,
          role: .caption,
          color: context.bull.textMuted,
        ),
      ],
    );
  }
}
