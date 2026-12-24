import '../generated/l10n/swap_localizations.dart' show SwapLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show FocusManager;

/// The alternative swap form used when an Ark wallet is available, aligned
/// with [SwapPage] on the Field Manual chrome and [BullTransferPairCard].
class ArkSwapPage extends StatelessWidget {
  static const _internalSegment = 'internal';
  static const _externalSegment = 'external';
  static const _pinnedFooterPadding = EdgeInsets.fromLTRB(
    BullSpacing.page,
    BullSpacing.xs,
    BullSpacing.page,
    BullSpacing.md,
  );
  static const _inlineFooterPadding = EdgeInsets.only(
    top: BullSpacing.xs,
    bottom: BullSpacing.md,
  );

  final String title;
  final VoidCallback onBack;
  final VoidCallback? onExternal;
  final Widget wallets;
  final Widget amount;
  final String balance;
  final String? error;
  final String? feeReview;
  final String continueLabel;
  final VoidCallback? onContinue;

  const ArkSwapPage({
    super.key,
    required this.title,
    required this.onBack,
    this.onExternal,
    required this.wallets,
    required this.amount,
    required this.balance,
    this.error,
    this.feeReview,
    required this.continueLabel,
    this.onContinue,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final copy = SwapLocalizations.of(context);
    final openExternal = onExternal;

    return BullScaffold(
      backgroundColor: colors.background,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: title, onBack: onBack),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                excludeFromSemantics: true,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final footerHeight =
                        _pinnedFooterPadding.vertical + BullSizes.button;
                    final pinActions =
                        constraints.maxHeight >= footerHeight * 2;
                    final footer = Padding(
                      padding: pinActions
                          ? _pinnedFooterPadding
                          : _inlineFooterPadding,
                      child: BullButton.primary(
                        label: continueLabel,
                        uppercase: true,
                        onPressed: onContinue,
                      ),
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, bodyConstraints) {
                              const padding = EdgeInsets.fromLTRB(
                                BullSpacing.page,
                                BullSpacing.xs,
                                BullSpacing.page,
                                BullSpacing.sm,
                              );
                              final minHeight =
                                  bodyConstraints.maxHeight.isFinite
                                  ? bodyConstraints.maxHeight - padding.vertical
                                  : 0.0;
                              return SingleChildScrollView(
                                padding: padding,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: minHeight > 0 ? minHeight : 0,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          BullSegmented(
                                            outlined: true,
                                            controlled: true,
                                            height: BullSizes.touchTarget,
                                            items: const {
                                              _internalSegment,
                                              _externalSegment,
                                            },
                                            initialValue: _internalSegment,
                                            disabledItems: openExternal == null
                                                ? const {_externalSegment}
                                                : const {},
                                            labelBuilder: (item) =>
                                                item == _externalSegment
                                                ? copy.swapSegmentExternal
                                                : copy.swapSegmentInternal,
                                            onSelected: (item) {
                                              if (item == _externalSegment) {
                                                openExternal?.call();
                                              }
                                            },
                                          ),
                                          const Gap(BullSpacing.sm),
                                          wallets,
                                        ],
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: BullSpacing.md,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            if (error case final err?) ...[
                                              Semantics(
                                                liveRegion: true,
                                                child: Text(
                                                  err,
                                                  textAlign: TextAlign.center,
                                                  style: type.body.copyWith(
                                                    fontWeight: FontWeight.w500,
                                                    color: colors.error,
                                                  ),
                                                ),
                                              ),
                                              const Gap(BullSpacing.xs),
                                            ],
                                            amount,
                                            const Gap(BullSpacing.xs),
                                            Text(
                                              balance,
                                              textAlign: TextAlign.center,
                                              style: type.caption.copyWith(
                                                color: colors.textMuted,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                            if (feeReview case final fee?) ...[
                                              const Gap(BullSpacing.xs),
                                              Text(
                                                fee,
                                                textAlign: TextAlign.center,
                                                style: type.caption.copyWith(
                                                  color: colors.textMuted,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      if (!pinActions)
                                        footer
                                      else
                                        const SizedBox.shrink(),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        if (pinActions) footer,
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
