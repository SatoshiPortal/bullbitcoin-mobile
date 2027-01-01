import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

import '../generated/l10n/ark_localizations.dart';
import 'ark_amount_text.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

final class ArkExitRequestData {
  final bool claim;
  final bool ready;
  final bool selectedOnly;
  final bool consumed;
  final List<String> ids;
  final BigInt? valueSats;
  final bool hidden;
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
    required this.valueSats,
    required this.hidden,
    required this.destination,
    required this.maximum,
    required this.eligible,
    required this.fees,
  });
}

class ArkExitRequestPage extends StatelessWidget {
  final ArkExitRequestData data;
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
    final loc = arkLocalizationsOf(context);
    final title = data.claim ? loc.arkExitClaimTitle : loc.arkNewEmergencyExit;
    final intro = data.claim ? loc.arkExitClaimBody : loc.arkExitChooseBody;
    final confirm = data.claim ? loc.arkExitReviewClaim : loc.arkExitReviewExit;
    final countLabel = data.claim
        ? loc.arkExitClaimCount
        : data.selectedOnly
        ? loc.arkExitSelected
        : loc.arkExitAvailableVtxos;
    final valueLabel = data.selectedOnly
        ? loc.arkExitSelectedValue
        : loc.arkExitAvailableValue;
    return BullScaffold(
      backgroundColor: context.bull.background,
      bottomNavigationBar: BullPinnedActions.bar(
        actions: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullButton.primary(
              label: confirm,
              uppercase: true,
              onPressed: data.ready ? onContinue : null,
            ),
            if (!data.claim && data.ids.isEmpty) ...[
              const Gap(BullSpacing.xs),
              BullText(
                loc.arkExitChooseAtLeastOne,
                role: BullTextRole.caption,
                color: context.bull.textMuted,
                textAlign: TextAlign.center,
              ),
            ],
          ],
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
                title: title,
                titleWidget: Semantics(
                  header: true,
                  child: BullText(title, role: BullTextRole.title),
                ),
                onBack: onBack,
              ),
              BullText(
                intro,
                role: BullTextRole.body,
                color: context.bull.textMuted,
              ),
              const Gap(BullSpacing.md),
              if (!data.claim) ...[
                BullSegmented(
                  items: {loc.arkExitAllEligible, loc.arkExitSelected},
                  height: BullSpacing.xxl,
                  disabledItems: data.consumed
                      ? {loc.arkExitAllEligible, loc.arkExitSelected}
                      : const {},
                  initialValue: data.selectedOnly
                      ? loc.arkExitSelected
                      : loc.arkExitAllEligible,
                  onSelected: (value) =>
                      onSelectMode(value == loc.arkExitSelected),
                ),
                const Gap(BullSpacing.md),
                if (data.selectedOnly) ...[
                  _chooser(context, loc),
                  const Gap(BullSpacing.md),
                ],
              ],
              BullDetailsTable(
                items: [
                  BullDetailsTableItem(
                    label: countLabel,
                    displayValue: data.ids.length.toString(),
                  ),
                  BullDetailsTableItem(
                    label: valueLabel,
                    displayWidget: _observedAmount(
                      context,
                      data.valueSats,
                      hidden: data.hidden,
                      style: context.bullType.label,
                      textAlign: TextAlign.end,
                    ),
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
                _section(context, loc.arkExitSendFundsTo, [
                  BullInputText(
                    label: loc.arkExitBitcoinAddress,
                    value: data.destination,
                    hint: loc.arkClaimDestination,
                    disabled: data.consumed,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: onDestination,
                  ),
                ]),
                const Gap(BullSpacing.md),
                _section(context, loc.arkExitFeesTitle, [
                  BullText(
                    loc.arkExitFeesAfterReview,
                    role: BullTextRole.caption,
                    color: context.bull.textMuted,
                  ),
                  const Gap(BullSpacing.sm),
                  // The claim view validates this exact digit string against its own limit.
                  BullInputText(
                    label: loc.arkExitMaximumClaimFee,
                    value: data.maximum,
                    digitsOnly: true,
                    onlyNumbers: true,
                    disabled: data.consumed,
                    onChanged: onMaximum,
                  ),
                ]),
              ] else ...[
                const Gap(BullSpacing.md),
                _fees(context, loc),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _chooser(BuildContext context, ArkLocalizations loc) {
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
                      loc.arkExitChooseVtxos,
                      role: BullTextRole.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                BullButton.primary(
                  label: allSelected
                      ? loc.arkExitClearAll
                      : loc.arkExitSelectAll,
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
                        _observedAmount(
                          context,
                          vtxo.sats,
                          hidden: data.hidden,
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (vtxo.blocksLeft case final blocks?)
                          BullText(
                            blocks > 0
                                ? loc.exitVtxoExpiresIn(blocks)
                                : loc.arkExitVtxoExpired,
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
  Widget _fees(BuildContext context, ArkLocalizations loc) {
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
            loc.arkExitEstimatedTotalFees,
            role: BullTextRole.label,
            color: colors.textMuted,
          ),
          const Gap(BullSpacing.xxs),
          if (fees.totalSats case final total?)
            _observedAmount(
              context,
              total,
              hidden: data.hidden,
              style: context.bullType.title.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          if (fees.loading) ...[
            const Gap(BullSpacing.xs),
            Semantics(
              label: loc.arkLoading,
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
              label: loc.arkExitBroadcastFees,
              note: loc.arkExitBroadcastFeesNote,
              value: _observedAmount(
                context,
                breakdown.broadcast,
                hidden: data.hidden,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.end,
              ),
            ),
            const Gap(BullSpacing.sm),
            _FeeLine(
              label: loc.arkExitClaimFee,
              note: loc.arkExitClaimFeeNote,
              value: _observedAmount(
                context,
                breakdown.claim,
                hidden: data.hidden,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.end,
              ),
            ),
            const Gap(BullSpacing.sm),
            Container(height: 1, color: colors.outlineVariant),
            const Gap(BullSpacing.sm),
            _FeeLine(
              label: loc.arkExitEstimatedToReceive,
              value: _observedAmount(
                context,
                breakdown.net,
                hidden: data.hidden,
                style: context.bullType.body.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.end,
              ),
            ),
          ],
          const Gap(BullSpacing.xs),
          BullText(
            loc.arkExitFeesEstimateNote,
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
  final BigInt? sats;
  final int? blocksLeft;
  final bool selected;

  const ArkExitChoiceData({
    required this.id,
    required this.sats,
    required this.blocksLeft,
    required this.selected,
  });
}

final class ArkExitEstimateData {
  final bool loading;
  final BigInt? totalSats;
  final String? failure;
  final ({BigInt broadcast, BigInt? claim, BigInt net})? breakdown;

  const ArkExitEstimateData({
    required this.loading,
    required this.totalSats,
    required this.failure,
    required this.breakdown,
  });
}

Widget _observedAmount(
  BuildContext context,
  BigInt? sats, {
  required bool hidden,
  required TextStyle style,
  TextAlign? textAlign,
}) {
  if (hidden || sats == null) {
    return Text(
      arkObservedSatsText(context, sats, hidden: hidden),
      style: style,
      textAlign: textAlign,
    );
  }
  return BullAmountText(
    amount: arkSatsMagnitude(context, sats),
    unit: BitcoinUnit.sats.code,
    style: style,
    textAlign: textAlign,
    semanticsLabel: arkSatsText(context, sats),
  );
}

class _FeeLine extends StatelessWidget {
  final String label;
  final String? note;
  final Widget value;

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
            Flexible(child: value),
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
