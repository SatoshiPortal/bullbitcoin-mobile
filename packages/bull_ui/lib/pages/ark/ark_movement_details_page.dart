import 'package:bull_ui/bull_ui.dart';

final class ArkMovementDetailsData {
  final bool? incoming;
  final bool failed;
  final String kind;
  final String? amount;
  final String? unit;
  final bool hideSign;
  final String? fiat;
  final List<ArkMovementDetailRowData> rows;
  final Widget? notice;

  const ArkMovementDetailsData({
    required this.incoming,
    required this.failed,
    required this.kind,
    required this.amount,
    required this.rows,
    this.unit,
    this.hideSign = false,
    this.fiat,
    this.notice,
  });
}

final class ArkMovementDetailsCopy {
  final String movementDetailsTitle;
  final String copied;

  const ArkMovementDetailsCopy({
    required this.movementDetailsTitle,
    required this.copied,
  });
}

class ArkMovementDetailsPage extends StatelessWidget {
  final ArkMovementDetailsData data;
  final ArkMovementDetailsCopy copy;
  final VoidCallback onClose;

  const ArkMovementDetailsPage({
    super.key,
    required this.data,
    required this.copy,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return BullPageShell(
      title: copy.movementDetailsTitle,
      onBack: onClose,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data.amount case final amount?) ...[
            BullAmountHero(
              amount: amount,
              unit: data.unit,
              fiat: data.fiat,
              sign: data.hideSign
                  ? BullAmountSign.none
                  : switch (data.incoming) {
                      true => BullAmountSign.credit,
                      false => BullAmountSign.debit,
                      null => BullAmountSign.none,
                    },
            ),
            const Gap(BullSpacing.lg),
          ],
          BullDetailsTable(
            framed: false,
            items: [
              for (final row in data.rows)
                BullDetailsTableItem(
                  label: row.label,
                  displayValue: row.displayValue,
                  mutedLabel: true,
                  singleLineLabel: true,
                  displayWidget: switch ((row.onTap, row.copyValue)) {
                    (final tap?, _) => BullTextLink(
                      text: row.displayValue,
                      onTap: tap,
                      copyValue: row.copyValue,
                      copiedMessage: copy.copied,
                      textAlign: TextAlign.end,
                    ),
                    (_, final value?) => BullCopyValue(
                      value: value,
                      text: row.displayValue,
                      copiedMessage: copy.copied,
                      textAlign: TextAlign.end,
                    ),
                    _ => null,
                  },
                ),
            ],
          ),
          if (data.notice case final notice?) ...[
            const Gap(BullSpacing.md),
            notice,
          ],
        ],
      ),
    );
  }
}

final class ArkMovementDetailRowData {
  final String label;
  final String displayValue;
  final String? copyValue;
  final VoidCallback? onTap;

  const ArkMovementDetailRowData({
    required this.label,
    required this.displayValue,
    this.copyValue,
    this.onTap,
  });
}
