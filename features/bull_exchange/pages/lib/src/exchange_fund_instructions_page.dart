import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icons, RichText;

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_fund_detail.dart';

typedef ExchangeFundInstruction = ({
  String label,
  String value,
  String? help,
  String? notice,
});

final class ExchangeFundInstructionsPage extends StatelessWidget {
  final VoidCallback onBack;
  final VoidCallback onDone;
  final Widget instructions;

  const ExchangeFundInstructionsPage({
    required this.onBack,
    required this.onDone,
    required this.instructions,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullPageShell(
      title: loc.exchangeDepositTitle,
      onBack: onBack,
      body: instructions,
      footer: BullButton.primary(
        label: loc.fundExchangeDoneButton,
        uppercase: true,
        onPressed: onDone,
      ),
    );
  }
}

final class ExchangeFundInstructions extends StatelessWidget {
  final String heading;
  final List<List<({String text, bool bold})>> intro;
  final List<String> steps;
  final String? notice;
  final String? note;
  final List<ExchangeFundInstruction> rows;
  final ({String caption, String payload})? qr;
  final VoidCallback? onOpenLink;

  const ExchangeFundInstructions({
    required this.heading,
    this.intro = const [],
    this.steps = const [],
    this.notice,
    this.note,
    this.rows = const [],
    this.qr,
    this.onOpenLink,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = context.bullType.body.copyWith(
      color: context.bull.textSecondary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BullText(heading, style: context.bullType.pageTitle),
        const Gap(16),
        for (final paragraph in intro) ...[
          RichText(
            text: TextSpan(
              children: [
                for (final part in paragraph)
                  TextSpan(
                    text: part.text,
                    style: part.bold
                        ? subtitle.copyWith(fontWeight: FontWeight.bold)
                        : subtitle,
                  ),
              ],
            ),
          ),
          const Gap(16),
        ],
        for (final step in steps) BullText(step, style: context.bullType.body),
        if (steps.isNotEmpty) const Gap(16),
        if (notice case final message?) ...[
          BullNotice(body: message),
          const Gap(24),
        ],
        if (rows.isNotEmpty) ...[
          BullListGroup(
            children: [
              for (final (index, row) in rows.indexed)
                FundExchangeDetail(
                  number: index + 1,
                  label: row.label,
                  helpText: row.help,
                  value: row.value,
                ),
            ],
          ),
          for (final row in rows)
            if (row.notice case final message?) ...[
              const Gap(BullSpacing.sm),
              BullNotice(body: message),
            ],
        ],
        if (note case final message?) ...[
          const Gap(BullSpacing.md),
          BullNotice(body: message),
        ],
        if (qr case (caption: final caption, payload: final payload))
          Center(
            child: Column(
              children: [
                BullText(
                  caption,
                  style: context.bullType.body,
                  textAlign: TextAlign.center,
                ),
                const Gap(8),
                BullQrCode(data: payload, size: 250, semanticsLabel: caption),
                const Gap(24),
              ],
            ),
          ),
        if (onOpenLink case final open?)
          BullButton.primary(
            label: ExchangeLocalizations.of(context)
                .fundExchangeCopOpenPaymentLink,
            iconData: Icons.open_in_new,
            onPressed: open,
          ),
      ],
    );
  }
}
