import 'package:bull_ui/bull_ui.dart';

final class ArkBoardAmountData {
  final String available;
  final String amount;
  final String? amountError;
  final String? minimumText;
  final String? failure;
  final bool minimumMissed;
  final bool busy;
  final bool inputDisabled;
  final bool unavailable;

  const ArkBoardAmountData({
    required this.available,
    required this.amount,
    required this.amountError,
    required this.minimumText,
    required this.failure,
    required this.minimumMissed,
    required this.busy,
    required this.inputDisabled,
    required this.unavailable,
  });
}

final class ArkBoardAmountCopy {
  final String continueAction;
  final String boardToArk;
  final String boardIntro;
  final String availableOnchain;
  final String amountToMove;
  final String satsUnit;
  final String maxAmount;
  final String nativeUnavailable;
  final String loadingLabel;

  const ArkBoardAmountCopy({
    required this.continueAction,
    required this.boardToArk,
    required this.boardIntro,
    required this.availableOnchain,
    required this.amountToMove,
    required this.satsUnit,
    required this.maxAmount,
    required this.nativeUnavailable,
    required this.loadingLabel,
  });
}

class ArkBoardAmountPage extends StatelessWidget {
  final ArkBoardAmountData data;
  final ArkBoardAmountCopy copy;
  final Widget? fiat;
  final VoidCallback onBack;
  final VoidCallback? onContinue;
  final ValueChanged<String> onEdit;

  const ArkBoardAmountPage({
    super.key,
    required this.data,
    required this.copy,
    required this.fiat,
    required this.onBack,
    required this.onContinue,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.lg,
            BullSpacing.sm,
            BullSpacing.lg,
            BullSpacing.lg,
          ),
          child: BullButton.primary(
            label: copy.continueAction,
            uppercase: true,
            height: 56,
            onPressed: onContinue,
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                top: BullSpacing.lg,
                bottom: BullSpacing.sm,
              ),
              child: BullTopBar(
                title: copy.boardToArk,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(copy.boardToArk, role: BullTextRole.subtitle),
                ),
                onBack: onBack,
              ),
            ),
            if (data.busy)
              Padding(
                padding: const EdgeInsets.only(bottom: BullSpacing.xs),
                child: Semantics(
                  label: copy.loadingLabel,
                  liveRegion: true,
                  child: const Center(child: BullLoader.small()),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.md,
                  BullSpacing.xxs,
                  BullSpacing.md,
                  BullSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BullText(
                      copy.boardIntro,
                      role: BullTextRole.body,
                      color: context.bull.textMuted,
                    ),
                    const Gap(BullSpacing.md),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: BullSpacing.md,
                        vertical: BullSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: context.bull.surface,
                        borderRadius: BorderRadius.circular(
                          context.bullShapes.card,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: BullText(
                              copy.availableOnchain,
                              role: BullTextRole.label,
                              color: context.bull.textMuted,
                            ),
                          ),
                          const Gap(BullSpacing.sm),
                          BullText(data.available, role: BullTextRole.subtitle),
                        ],
                      ),
                    ),
                    const Gap(BullSpacing.md),
                    BullText(
                      copy.amountToMove,
                      role: BullTextRole.label,
                      fontWeight: FontWeight.w700,
                    ),
                    const Gap(BullSpacing.xs),
                    BullInputText(
                      semanticLabel: copy.amountToMove,
                      value: data.amount,
                      hint: '0',
                      suffixText: copy.satsUnit,
                      style: context.bullType.headline,
                      digitsOnly: true,
                      onlyNumbers: true,
                      disabled: data.inputDisabled,
                      rightIcon: Padding(
                        padding: const EdgeInsets.all(BullSpacing.xxs),
                        child: BullButton.primary(
                          label: copy.maxAmount,
                          size: BullButtonSize.small,
                          uppercase: true,
                          compact: true,
                          height: 40,
                          width: 64,
                          onPressed: null,
                        ),
                      ),
                      onChanged: onEdit,
                    ),
                    const Gap(BullSpacing.xs),
                    ?fiat,
                    for (final (text, isError) in [
                      if (data.amountError case final error?) (error, true),
                      if (data.minimumText case final text?)
                        (text, data.minimumMissed),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: BullSpacing.xxs,
                        ),
                        child: Semantics(
                          liveRegion: isError,
                          child: BullText(
                            text,
                            role: BullTextRole.caption,
                            color: isError
                                ? context.bull.error
                                : context.bull.textMuted,
                          ),
                        ),
                      ),
                    // Like the app's forms: why it was refused, in red, no
                    // frame. The user may simply try again.
                    if (data.failure case final failure?) ...[
                      const Gap(BullSpacing.md),
                      Semantics(
                        liveRegion: true,
                        child: BullText(
                          failure,
                          role: BullTextRole.body,
                          fontWeight: FontWeight.w500,
                          color: context.bull.error,
                          textAlign: TextAlign.center,
                          maxLines: 5,
                        ),
                      ),
                    ],
                    if (data.unavailable) ...[
                      const Gap(BullSpacing.md),
                      BullText(
                        copy.nativeUnavailable,
                        role: BullTextRole.body,
                        fontWeight: FontWeight.w500,
                        color: context.bull.error,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
