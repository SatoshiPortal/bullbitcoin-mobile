import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show ScrollViewKeyboardDismissBehavior;

import 'ark_l10n.dart' show arkLocalizationsOf;

typedef ArkAutoswapField = ({
  String value,
  String? error,
  ValueChanged<String> onChanged,
});

/// A null [name] is the Secure Bitcoin wallet.
typedef ArkAutoswapWalletOption = ({String id, String? name});

final class ArkAutoswapPageData {
  final bool loading;
  final String? failure;
  final ArkAutoswapField trigger;
  final ArkAutoswapField target;
  final ArkAutoswapField maxFee;
  final List<ArkAutoswapWalletOption> wallets;
  final String? walletId;
  const ArkAutoswapPageData({
    required this.loading,
    required this.failure,
    required this.trigger,
    required this.target,
    required this.maxFee,
    required this.wallets,
    required this.walletId,
  });
}

class ArkAutoswapPage extends StatelessWidget {
  final ArkAutoswapPageData data;
  final VoidCallback onBack;
  final ValueChanged<String>? onWallet;
  final VoidCallback? onSave;

  const ArkAutoswapPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onWallet,
    required this.onSave,
  });

  /// The app's autoswap settings page, with a Save button: a half-typed amount
  /// must never move funds.
  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return BullPageShell(
      title: loc.arkAutoswapSettings,
      onBack: onBack,
      progress: BullFadingLinearProgress(trigger: data.loading),
      scrollable: false,
      footer: BullButton.primary(
        label: loc.arkAutoswapSave,
        uppercase: true,
        onPressed: onSave,
      ),
      body: BullKeyboardActions(
        doneText: loc.done,
        disableScroll: true,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (data.failure case final failure?)
                Semantics(
                  liveRegion: true,
                  child: BullInfoCard(
                    description: failure,
                    tagColor: context.bull.error,
                    bgColor: context.bull.errorContainer,
                  ),
                ),
              if (!data.loading) ..._form(context),
              const Gap(BullSpacing.lg),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _form(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return [
      const Gap(BullSpacing.md),
      _Field(
        label: loc.arkAutoswapTarget,
        description: loc.arkAutoswapTargetInfo,
        unit: loc.arkSatsUnit,
        field: data.target,
        digitsOnly: true,
      ),
      const Gap(BullSpacing.md),
      _Field(
        label: loc.arkAutoswapTrigger,
        description: loc.arkAutoswapTriggerInfo,
        unit: loc.arkSatsUnit,
        field: data.trigger,
        digitsOnly: true,
      ),
      const Gap(BullSpacing.md),
      _Field(
        label: loc.arkAutoswapMaxFee,
        description: loc.arkAutoswapMaxFeeInfo,
        unit: '%',
        field: data.maxFee,
        digitsOnly: false,
      ),
      if (data.wallets.isNotEmpty) ...[
        const Gap(BullSpacing.md),
        _Label(loc.arkAutoswapWallet),
        const Gap(BullSpacing.xs),
        MergeSemantics(
          child: Semantics(
            label: loc.arkAutoswapWallet,
            child: BullDropdown<String>(
              items: [
                for (final wallet in data.wallets)
                  BullPickerItem(
                    value: wallet.id,
                    label: wallet.name ?? loc.exitSecureBitcoinWallet,
                  ),
              ],
              value: data.walletId,
              onChanged: onWallet,
            ),
          ),
        ),
        const Gap(BullSpacing.xxs),
        _Description(loc.arkAutoswapWalletInfo),
      ],
    ];
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) => BullText(
    text,
    style: context.bullType.body.copyWith(
      fontWeight: FontWeight.w500,
      color: context.bull.text,
    ),
  );
}

class _Description extends StatelessWidget {
  final String text;
  const _Description(this.text);

  @override
  Widget build(BuildContext context) => BullText(
    text,
    style: context.bullType.caption.copyWith(color: context.bull.textMuted),
  );
}

class _Field extends StatelessWidget {
  final String label;
  final String description;
  final String unit;
  final ArkAutoswapField field;
  final bool digitsOnly;
  const _Field({
    required this.label,
    required this.description,
    required this.unit,
    required this.field,
    required this.digitsOnly,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Label(label),
      const Gap(BullSpacing.xs),
      BullInputText(
        semanticLabel: label,
        value: field.value,
        suffixText: unit,
        digitsOnly: digitsOnly,
        onlyNumbers: true,
        onChanged: field.onChanged,
      ),
      if (field.error case final error?) ...[
        const Gap(BullSpacing.xs),
        Semantics(
          liveRegion: true,
          child: BullText(
            error,
            style: context.bullType.label.copyWith(
              fontWeight: FontWeight.w400,
              color: context.bull.error,
            ),
          ),
        ),
      ],
      const Gap(BullSpacing.xxs),
      _Description(description),
    ],
  );
}
