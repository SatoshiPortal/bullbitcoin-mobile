import 'package:bull_ui/bull_ui.dart';

final class ArkExitRequestData {
  final bool claim;
  final bool ready;
  final bool selectedOnly;
  final bool consumed;
  final List<String> ids;
  final String value;
  final String destination;
  final String maximum;
  final List<ArkExitChoiceData> eligible;
  final ArkExitEstimateData fees;

  const ArkExitRequestData({
    required this.claim,
    required this.ready,
    required this.selectedOnly,
    required this.consumed,
    required this.ids,
    required this.value,
    required this.destination,
    required this.maximum,
    required this.eligible,
    required this.fees,
  });
}

final class ArkExitRequestCopy {
  final String exitChooseAtLeastOne;
  final String exitAllEligible;
  final String exitSelected;
  final String exitSendFundsTo;
  final String exitBitcoinAddress;
  final String claimDestination;
  final String exitFeesTitle;
  final String exitFeesAfterReview;
  final String exitMaximumClaimFee;
  final String exitChooseVtxos;
  final String exitClearAll;
  final String exitSelectAll;
  final String exitEstimatedTotalFees;
  final String exitBroadcastFees;
  final String exitBroadcastFeesNote;
  final String exitClaimFee;
  final String exitClaimFeeNote;
  final String exitEstimatedToReceive;
  final String exitFeesEstimateNote;
  final String confirm;
  final String title;
  final String intro;
  final String count;
  final String value;
  final String loadingLabel;

  const ArkExitRequestCopy({
    required this.exitChooseAtLeastOne,
    required this.exitAllEligible,
    required this.exitSelected,
    required this.exitSendFundsTo,
    required this.exitBitcoinAddress,
    required this.claimDestination,
    required this.exitFeesTitle,
    required this.exitFeesAfterReview,
    required this.exitMaximumClaimFee,
    required this.exitChooseVtxos,
    required this.exitClearAll,
    required this.exitSelectAll,
    required this.exitEstimatedTotalFees,
    required this.exitBroadcastFees,
    required this.exitBroadcastFeesNote,
    required this.exitClaimFee,
    required this.exitClaimFeeNote,
    required this.exitEstimatedToReceive,
    required this.exitFeesEstimateNote,
    required this.confirm,
    required this.title,
    required this.intro,
    required this.count,
    required this.value,
    required this.loadingLabel,
  });
}

class ArkExitRequestPage extends StatelessWidget {
  final ArkExitRequestData data;
  final ArkExitRequestCopy copy;
  final VoidCallback onBack;
  final VoidCallback onContinue;
  final ValueChanged<bool> onSelectMode;
  final ValueChanged<bool> onSelectAll;
  final void Function(String, bool) onSelectVtxo;
  final ValueChanged<String> onDestination;
  final ValueChanged<String> onMaximum;

  const ArkExitRequestPage({
    super.key,
    required this.data,
    required this.copy,
    required this.onBack,
    required this.onContinue,
    required this.onSelectMode,
    required this.onSelectAll,
    required this.onSelectVtxo,
    required this.onDestination,
    required this.onMaximum,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.md,
            BullSpacing.xs,
            BullSpacing.md,
            BullSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullButton.primary(
                label: copy.confirm,
                uppercase: true,
                onPressed: data.ready ? onContinue : null,
              ),
              if (!data.claim && data.ids.isEmpty) ...[
                const Gap(BullSpacing.xs),
                BullText(
                  copy.exitChooseAtLeastOne,
                  role: BullTextRole.caption,
                  color: context.bull.textMuted,
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            BullSpacing.md,
            BullSpacing.zero,
            BullSpacing.md,
            BullSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BullTopBar(
                title: copy.title,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(copy.title, role: BullTextRole.title),
                ),
                onBack: onBack,
              ),
              BullText(
                copy.intro,
                role: BullTextRole.body,
                color: context.bull.textMuted,
              ),
              const Gap(BullSpacing.md),
              if (!data.claim) ...[
                BullSegmented(
                  items: {copy.exitAllEligible, copy.exitSelected},
                  height: BullSpacing.xxl,
                  disabledItems: data.consumed
                      ? {copy.exitAllEligible, copy.exitSelected}
                      : const {},
                  initialValue: data.selectedOnly
                      ? copy.exitSelected
                      : copy.exitAllEligible,
                  onSelected: (value) =>
                      onSelectMode(value == copy.exitSelected),
                ),
                const Gap(BullSpacing.md),
                if (data.selectedOnly) ...[
                  _chooser(context),
                  const Gap(BullSpacing.md),
                ],
              ],
              BullDetailsTable(
                items: [
                  BullDetailsTableItem(
                    label: copy.count,
                    displayValue: data.ids.length.toString(),
                  ),
                  BullDetailsTableItem(
                    label: copy.value,
                    displayValue: data.value,
                  ),
                ],
              ),
              if (data.claim) ...[
                const Gap(BullSpacing.xs),
                for (final id in data.ids)
                  BullText(
                    id,
                    role: BullTextRole.caption,
                    color: context.bull.textMuted,
                  ),
              ],
              if (data.claim) ...[
                const Gap(BullSpacing.md),
                _section(context, copy.exitSendFundsTo, [
                  BullText(
                    copy.exitBitcoinAddress,
                    role: BullTextRole.label,
                    color: context.bull.textMuted,
                  ),
                  const Gap(BullSpacing.xxs),
                  BullInputText(
                    semanticLabel: copy.exitBitcoinAddress,
                    value: data.destination,
                    hint: copy.claimDestination,
                    disabled: data.consumed,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: onDestination,
                  ),
                ]),
                const Gap(BullSpacing.md),
                _section(context, copy.exitFeesTitle, [
                  BullText(
                    copy.exitFeesAfterReview,
                    role: BullTextRole.caption,
                    color: context.bull.textMuted,
                  ),
                  const Gap(BullSpacing.sm),
                  BullText(
                    copy.exitMaximumClaimFee,
                    role: BullTextRole.label,
                    color: context.bull.textMuted,
                  ),
                  const Gap(BullSpacing.xxs),
                  BullInputText(
                    semanticLabel: copy.exitMaximumClaimFee,
                    value: data.maximum,
                    hint: copy.exitMaximumClaimFee,
                    digitsOnly: true,
                    onlyNumbers: true,
                    disabled: data.consumed,
                    onChanged: onMaximum,
                  ),
                ]),
              ] else ...[
                const Gap(BullSpacing.md),
                _fees(context),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _chooser(BuildContext context) {
    final eligible = data.eligible;
    final allSelected =
        eligible.isNotEmpty && eligible.every((v) => v.selected);
    return Container(
      decoration: BoxDecoration(
        color: context.bull.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.md,
              BullSpacing.xs,
              BullSpacing.xs,
              BullSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: BullText(
                      copy.exitChooseVtxos,
                      role: BullTextRole.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                BullButton.primary(
                  label: allSelected ? copy.exitClearAll : copy.exitSelectAll,
                  size: BullButtonSize.small,
                  uppercase: true,
                  onPressed: data.consumed || eligible.isEmpty
                      ? null
                      : () => onSelectAll(!allSelected),
                  compact: true,
                  height: BullSpacing.xxl,
                ),
              ],
            ),
          ),
          for (final vtxo in eligible) ...[
            Container(height: 1, color: context.bull.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.xs),
              child: Row(
                children: [
                  BullCheckbox(
                    semanticLabel: vtxo.id,
                    checked: vtxo.selected,
                    disabled: data.consumed,
                    onChanged: data.consumed
                        ? null
                        : (checked) => onSelectVtxo(vtxo.id, checked),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BullText(
                          vtxo.amount,
                          role: BullTextRole.body,
                          fontWeight: FontWeight.w600,
                        ),
                        if (vtxo.expiry case final expiry?)
                          BullText(
                            expiry,
                            role: BullTextRole.caption,
                            color: context.bull.textMuted,
                          ),
                      ],
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                  Flexible(
                    child: BullText(
                      vtxo.id,
                      role: BullTextRole.caption,
                      color: context.bull.textMuted,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Gap(BullSpacing.xs),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, List<Widget> children) =>
      Container(
        padding: const EdgeInsets.all(BullSpacing.md),
        decoration: BoxDecoration(
          color: context.bull.surface,
          borderRadius: BorderRadius.circular(context.bullShapes.card),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: BullText(
                title,
                role: BullTextRole.body,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Gap(BullSpacing.sm),
            ...children,
          ],
        ),
      );
  Widget _fees(BuildContext context) {
    final colors = context.bull;
    final fees = data.fees;
    return Container(
      padding: const EdgeInsets.all(BullSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(context.bullShapes.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullText(
            copy.exitEstimatedTotalFees,
            role: BullTextRole.label,
            color: colors.textMuted,
          ),
          const Gap(BullSpacing.xxs),
          if (fees.total case final total?)
            BullText(
              total,
              role: BullTextRole.title,
              fontWeight: FontWeight.w700,
            ),
          if (fees.loading) ...[
            const Gap(BullSpacing.xs),
            Semantics(
              label: copy.loadingLabel,
              liveRegion: true,
              child: const BullFadingLinearProgress(trigger: true),
            ),
          ],
          if (fees.failure case final failure?) ...[
            const Gap(BullSpacing.xs),
            // Refused: why, in red, as the app shows it.
            BullText(
              failure,
              role: BullTextRole.body,
              fontWeight: FontWeight.w500,
              color: colors.error,
              textAlign: TextAlign.center,
              maxLines: 5,
            ),
          ],
          if (fees.breakdown case final breakdown?) ...[
            const Gap(BullSpacing.sm),
            _FeeLine(
              label: copy.exitBroadcastFees,
              note: copy.exitBroadcastFeesNote,
              value: breakdown.broadcast,
            ),
            const Gap(BullSpacing.sm),
            _FeeLine(
              label: copy.exitClaimFee,
              note: copy.exitClaimFeeNote,
              value: breakdown.claim,
            ),
            const Gap(BullSpacing.sm),
            Container(height: 1, color: colors.outlineVariant),
            const Gap(BullSpacing.sm),
            _FeeLine(label: copy.exitEstimatedToReceive, value: breakdown.net),
          ],
          const Gap(BullSpacing.xs),
          BullText(
            copy.exitFeesEstimateNote,
            role: BullTextRole.caption,
            color: colors.textMuted,
          ),
        ],
      ),
    );
  }
}

final class ArkExitChoiceData {
  final String id;
  final String amount;
  final String? expiry;
  final bool selected;

  const ArkExitChoiceData({
    required this.id,
    required this.amount,
    required this.expiry,
    required this.selected,
  });
}

final class ArkExitEstimateData {
  final bool loading;
  final String? total;
  final String? failure;
  final ({String broadcast, String claim, String net})? breakdown;

  const ArkExitEstimateData({
    required this.loading,
    required this.total,
    required this.failure,
    required this.breakdown,
  });
}

class _FeeLine extends StatelessWidget {
  final String label;
  final String? note;
  final String value;

  const _FeeLine({required this.label, required this.value, this.note});

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: BullText(
                label,
                role: BullTextRole.body,
                color: context.bull.textMuted,
              ),
            ),
            const Gap(BullSpacing.sm),
            BullText(
              value,
              role: BullTextRole.body,
              fontWeight: FontWeight.w600,
            ),
          ],
        ),
        if (note != null)
          BullText(
            note,
            role: BullTextRole.caption,
            color: context.bull.textMuted,
          ),
      ],
    );
  }
}
