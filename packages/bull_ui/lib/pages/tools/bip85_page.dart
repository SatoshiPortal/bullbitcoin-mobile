import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class Bip85Page extends StatelessWidget {
  const Bip85Page({
    super.key,
    required this.title,
    required this.warning,
    required this.mnemonicLabel,
    required this.hexLabel,
    this.onDeriveMnemonic,
    this.onDeriveHex,
    this.onBack,
    this.loading = false,
    this.derivationCount = 0,
    this.derivationBuilder,
  });

  final String title;
  final String warning;
  final String mnemonicLabel;
  final String hexLabel;
  final VoidCallback? onDeriveMnemonic;
  final VoidCallback? onDeriveHex;
  final VoidCallback? onBack;
  final bool loading;
  final int derivationCount;
  final IndexedWidgetBuilder? derivationBuilder;

  @override
  Widget build(BuildContext context) => BullScaffold(
    appBar: AppBar(
      forceMaterialTransparency: true,
      automaticallyImplyLeading: false,
      flexibleSpace: BullTopBar(onBack: onBack, title: title),
    ),
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: BullSpacing.xs),
              child: Center(child: BullLoader.small()),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.sm,
              BullSpacing.page,
              BullSpacing.md,
            ),
            child: BullNotice(body: warning, tone: BullNoticeTone.warning),
          ),
          Expanded(
            child: switch (derivationBuilder) {
              final builder? when derivationCount > 0 => ListView.separated(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.page,
                ),
                itemCount: derivationCount,
                separatorBuilder: (context, _) => Divider(
                  height: BullSizes.borderHairline,
                  thickness: BullSizes.borderHairline,
                  color: context.bull.outlineVariant,
                ),
                itemBuilder: builder,
              ),
              _ => const SizedBox.shrink(),
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.sm,
              BullSpacing.page,
              BullSpacing.lg,
            ),
            child: Row(
              children: [
                Expanded(
                  child: BullButton.secondary(
                    onPressed: onDeriveHex,
                    label: hexLabel,
                    uppercase: true,
                  ),
                ),
                const Gap(BullSpacing.sm),
                Expanded(
                  child: BullButton.primary(
                    onPressed: onDeriveMnemonic,
                    label: mnemonicLabel,
                    uppercase: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
