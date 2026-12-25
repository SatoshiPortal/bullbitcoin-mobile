import 'package:bull_ui/bull_ui.dart';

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

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: BullButton.primary(
            label: loc.arkAutoswapSave,
            uppercase: true,
            height: 56,
            onPressed: onSave,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: loc.arkAutoswapSettings, onBack: onBack),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(BullSpacing.page),
                child: data.loading
                    ? Semantics(
                        label: loc.arkLoading,
                        liveRegion: true,
                        child: const ExcludeSemantics(
                          child: Column(
                            children: [
                              BullShimmerLine(),
                              BullShimmerLine(),
                              BullShimmerLine(),
                            ],
                          ),
                        ),
                      )
                    : _form(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullText(
          loc.arkAutoswapIntro,
          role: BullTextRole.body,
          color: context.bull.textMuted,
        ),
        if (data.failure case final failure?) ...[
          const Gap(BullSpacing.md),
          Semantics(
            liveRegion: true,
            child: BullText(
              failure,
              role: BullTextRole.body,
              color: context.bull.error,
              maxLines: 5,
            ),
          ),
        ],
        const Gap(BullSpacing.md),
        _Field(
          label: loc.arkAutoswapTrigger,
          unit: loc.arkSatsUnit,
          field: data.trigger,
          digitsOnly: true,
        ),
        const Gap(BullSpacing.md),
        _Field(
          label: loc.arkAutoswapTarget,
          unit: loc.arkSatsUnit,
          field: data.target,
          digitsOnly: true,
        ),
        const Gap(BullSpacing.md),
        _Field(
          label: loc.arkAutoswapMaxFee,
          unit: '%',
          field: data.maxFee,
          digitsOnly: false,
        ),
        if (data.wallets.isNotEmpty) ...[
          const Gap(BullSpacing.md),
          BullText(
            loc.arkAutoswapWallet,
            role: BullTextRole.label,
            fontWeight: FontWeight.w700,
          ),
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
        ],
      ],
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final String unit;
  final ArkAutoswapField field;
  final bool digitsOnly;
  const _Field({
    required this.label,
    required this.unit,
    required this.field,
    required this.digitsOnly,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullText(label, role: BullTextRole.label, fontWeight: FontWeight.w700),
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
            role: BullTextRole.caption,
            color: context.bull.error,
          ),
        ),
      ],
    ],
  );
}
