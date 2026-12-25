import 'package:bull_ui/bull_ui.dart';

import 'ark_amount_text.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

enum ArkBoardAmountIssue { invalid, insufficient }

final class ArkBoardAmountData {
  final BigInt? availableSats;
  final bool hidden;
  final String input;
  final ArkBoardAmountIssue? issue;
  final String? amountError;
  final int? minimumSats;
  final String? failure;
  final bool minimumMissed;
  final bool busy;
  final bool inputDisabled;
  final bool unavailable;

  const ArkBoardAmountData({
    required this.availableSats,
    required this.hidden,
    required this.input,
    required this.issue,
    required this.amountError,
    required this.minimumSats,
    required this.failure,
    required this.minimumMissed,
    required this.busy,
    required this.inputDisabled,
    required this.unavailable,
  });
}

class ArkBoardAmountPage extends StatelessWidget {
  final ArkBoardAmountData data;
  final Widget? fiat;
  final VoidCallback onBack;
  final VoidCallback? onContinue;
  final ValueChanged<String> onEdit;

  const ArkBoardAmountPage({
    super.key,
    required this.data,
    required this.fiat,
    required this.onBack,
    required this.onContinue,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final minimumText = switch (data.minimumSats) {
      final minimum? => loc.arkBoardMinimum(minimum),
      null => null,
    };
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
            label: loc.arkContinueAction,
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
                title: loc.arkBoardToArk,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(
                    loc.arkBoardToArk,
                    role: BullTextRole.subtitle,
                  ),
                ),
                onBack: onBack,
              ),
            ),
            Semantics(
              label: data.busy ? loc.arkLoading : null,
              liveRegion: data.busy,
              child: BullFadingLinearProgress(trigger: data.busy),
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
                      loc.arkBoardIntro,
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
                              loc.arkAvailableOnchain,
                              role: BullTextRole.label,
                              color: context.bull.textMuted,
                            ),
                          ),
                          const Gap(BullSpacing.sm),
                          BullText(
                            arkObservedSatsText(
                              context,
                              data.availableSats,
                              hidden: data.hidden,
                            ),
                            role: BullTextRole.subtitle,
                          ),
                        ],
                      ),
                    ),
                    const Gap(BullSpacing.md),
                    BullText(
                      loc.arkAmountToMove,
                      role: BullTextRole.label,
                      fontWeight: FontWeight.w700,
                    ),
                    const Gap(BullSpacing.xs),
                    BullInputText(
                      semanticLabel: loc.arkAmountToMove,
                      value: data.input,
                      hint: '0',
                      suffixText: loc.arkSatsUnit,
                      style: context.bullType.headline,
                      digitsOnly: true,
                      onlyNumbers: true,
                      disabled: data.inputDisabled,
                      rightIcon: Padding(
                        padding: const EdgeInsets.all(BullSpacing.xxs),
                        child: BullButton.primary(
                          label: loc.arkMaxAmount,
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
                      if (switch (data.issue) {
                            ArkBoardAmountIssue.invalid =>
                              loc.arkBoardAmountInvalid,
                            ArkBoardAmountIssue.insufficient =>
                              loc.arkInsufficient,
                            null => data.amountError,
                          }
                          case final error?)
                        (error, true),
                      if (minimumText != null)
                        (minimumText, data.minimumMissed),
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
                        loc.arkNativeUnavailable,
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
