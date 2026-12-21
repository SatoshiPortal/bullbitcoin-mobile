import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class Bip85Page extends StatelessWidget {
  const Bip85Page({
    super.key,
    required this.onBack,
    required this.onDeriveMnemonic,
    required this.onDeriveHex,
    required this.loading,
    required this.derivationCount,
    required this.derivationBuilder,
  });

  final VoidCallback onBack;
  final VoidCallback? onDeriveMnemonic;
  final VoidCallback? onDeriveHex;
  final bool loading;

  /// How many derivations [derivationBuilder] can build.
  ///
  /// The page never receives the derived entropy: the caller seals each row in
  /// its own widget, so nothing secret reaches this library.
  final int derivationCount;
  final IndexedWidgetBuilder derivationBuilder;

  @override
  Widget build(BuildContext context) {
    final loc = BullUiLocalizations.of(context);
    return BullScaffold(
      appBar: AppBar(
        forceMaterialTransparency: true,
        automaticallyImplyLeading: false,
        flexibleSpace: BullTopBar(onBack: onBack, title: loc.bip85Title),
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
              child: BullNotice(
                body: loc.bip85ExperimentalWarning,
                tone: BullNoticeTone.warning,
              ),
            ),
            Expanded(
              child: derivationCount > 0
                  ? ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: BullSpacing.page,
                      ),
                      itemCount: derivationCount,
                      separatorBuilder: (context, _) => Divider(
                        height: BullSizes.borderHairline,
                        thickness: BullSizes.borderHairline,
                        color: context.bull.outlineVariant,
                      ),
                      itemBuilder: derivationBuilder,
                    )
                  : const SizedBox.shrink(),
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
                      label: loc.bip85NextHex,
                      uppercase: true,
                    ),
                  ),
                  const Gap(BullSpacing.sm),
                  Expanded(
                    child: BullButton.primary(
                      onPressed: onDeriveMnemonic,
                      label: loc.bip85NextMnemonic,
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
}
