import '../generated/l10n/bip85_localizations.dart' show Bip85Localizations;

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
    final loc = Bip85Localizations.of(context);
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
            BullFadingLinearProgress(trigger: loading),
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
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: BullSpacing.page,
                      ),
                      child: BullListGroup(
                        children: [
                          for (var i = 0; i < derivationCount; i++)
                            derivationBuilder(context, i),
                        ],
                      ),
                    )
                  : loading
                  ? _Bip85ListSkeleton(loadingLabel: loc.txDetailsLoading)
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

class _Bip85ListSkeleton extends StatelessWidget {
  const _Bip85ListSkeleton({required this.loadingLabel});

  final String loadingLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: loadingLabel,
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
          child: BullListGroup(
            children: [
              for (var i = 0; i < 4; i++)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: BullSizes.row),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: BullSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BullShimmerLine(
                                width: i.isEven ? 140 : 112,
                                height: 14,
                                padding: EdgeInsets.zero,
                              ),
                              const Gap(BullSpacing.xs),
                              BullShimmerLine(
                                width: i.isEven ? 180 : 156,
                                height: 12,
                                padding: EdgeInsets.zero,
                              ),
                            ],
                          ),
                        ),
                        const Gap(BullSpacing.sm),
                        const BullShimmerLine(
                          width: 64,
                          height: 14,
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
