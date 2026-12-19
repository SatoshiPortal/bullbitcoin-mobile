import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/funding_rail_copy.dart';
import 'package:bull_exchange/src/funding/widgets/fund_exchange_detail.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullListGroup,
        BullNotice,
        BullQrCode,
        BullSpacing,
        BullText,
        BullThemeX,
        BullTypographyX,
        Gap;
import 'package:exchange/funding.dart';
import 'package:material_ui/material_ui.dart';

/// The one instructions screen body for every rail (composition §3.2): the
/// rail's copy around the server's values, as rows, a QR code or a link.
/// It is only built with instructions the exchange gave; there is no
/// placeholder value (FUND-1).
class FundingInstructionsView extends StatelessWidget {
  const FundingInstructionsView({
    super.key,
    required this.rail,
    required this.instructions,
    required this.onOpenLink,
  });

  final FundingRail rail;
  final FundingInstructions instructions;
  final void Function(Uri link) onOpenLink;

  @override
  Widget build(BuildContext context) {
    final copy = rail.instructionsCopy(context);
    final subtitle = context.bullType.body.copyWith(
      color: context.bull.textSecondary,
    );
    return Column(
      crossAxisAlignment: .start,
      children: [
        BullText(copy.title, style: context.bullType.pageTitle),
        const Gap(16.0),
        for (final paragraph in copy.intro) ...[
          RichText(
            text: TextSpan(
              children: [
                for (final part in paragraph)
                  TextSpan(
                    text: part.text,
                    style: part.bold
                        ? subtitle.copyWith(fontWeight: .bold)
                        : subtitle,
                  ),
              ],
            ),
          ),
          const Gap(16.0),
        ],
        for (final step in copy.steps)
          BullText(step, style: context.bullType.body),
        if (copy.steps.isNotEmpty) const Gap(16.0),
        if (copy.notice case final notice?) ...[
          _Notice(text: notice),
          const Gap(24.0),
        ],
        ...switch (instructions) {
          FundingInstructionRows(:final rows) => [
            BullListGroup(
              children: [
                for (final (index, row) in rows.indexed)
                  FundExchangeDetail(
                    number: index + 1,
                    label: copy.fields[row.field]!.label,
                    helpText: copy.fields[row.field]!.help,
                    value: row.value,
                  ),
              ],
            ),
            for (final row in rows)
              if (copy.fields[row.field]!.notice case final notice?) ...[
                const Gap(BullSpacing.sm),
                _Notice(text: notice),
              ],
            if (copy.note case final note?) ...[
              const Gap(BullSpacing.md),
              _Notice(text: note),
            ],
          ],
          FundingInstructionQr(:final payload) => [
            Center(
              child: Column(
                children: [
                  BullText(
                    copy.fields[InstructionField.transferCode]!.label,
                    style: context.bullType.body,
                    textAlign: .center,
                  ),
                  const Gap(8.0),
                  BullQrCode(
                    data: payload,
                    size: 250,
                    semanticsLabel:
                        copy.fields[InstructionField.transferCode]!.label,
                  ),
                  const Gap(24.0),
                ],
              ),
            ),
          ],
          FundingInstructionLink(:final link) => [
            BullButton.primary(
              label: context.loc.fundExchangeCopOpenPaymentLink,
              iconData: Icons.open_in_new,
              onPressed: () => onOpenLink(link),
            ),
          ],
        },
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => BullNotice(body: text);
}
