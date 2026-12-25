import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/funding/presentation/funding_rail_copy.dart';
import 'package:bull_ui/bull_ui.dart' show BullNotice, BullNoticeTone;
import 'package:exchange/funding.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeFundInstruction, ExchangeFundInstructions;
import 'package:material_ui/material_ui.dart';

/// Adapts the server's instruction variants to the shared presentation.
class FundingInstructionsView extends StatelessWidget {
  final FundingRail rail;
  final FundingInstructions instructions;
  final void Function(Uri link) onOpenLink;

  const FundingInstructionsView({
    super.key,
    required this.rail,
    required this.instructions,
    required this.onOpenLink,
  });

  @override
  Widget build(BuildContext context) {
    final copy = rail.instructionsCopy(context);
    final rows = <ExchangeFundInstruction>[];
    ({String caption, String payload})? qr;
    VoidCallback? open;
    switch (instructions) {
      case FundingInstructionRows(rows: final source):
        for (final row in source) {
          final field = copy.fields[row.field];
          if (field == null) return _unavailable(context);
          rows.add((
            label: field.label,
            value: row.value,
            help: field.help,
            notice: field.notice,
          ));
        }
      case FundingInstructionQr(:final payload):
        final field = copy.fields[InstructionField.transferCode];
        if (field == null) return _unavailable(context);
        qr = (caption: field.label, payload: payload);
      case FundingInstructionLink(:final link):
        open = () => onOpenLink(link);
    }
    return ExchangeFundInstructions(
      heading: copy.title,
      intro: [
        for (final paragraph in copy.intro)
          [for (final part in paragraph) (text: part.text, bold: part.bold)],
      ],
      steps: copy.steps,
      notice: copy.notice,
      note: instructions is FundingInstructionRows ? copy.note : null,
      rows: rows,
      qr: qr,
      onOpenLink: open,
    );
  }

  Widget _unavailable(BuildContext context) => BullNotice(
    body: context.loc.oopsSomethingWentWrong,
    tone: BullNoticeTone.error,
  );
}
