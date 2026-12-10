import 'package:bull_ui/bull_ui.dart';

final class ArkMovementDetailsData {
  final bool? incoming;
  final bool failed;
  final String kind;
  final String amount;
  final List<ArkMovementDetailRowData> rows;

  const ArkMovementDetailsData({
    required this.incoming,
    required this.failed,
    required this.kind,
    required this.amount,
    required this.rows,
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

class ArkMovementDetailsView extends StatelessWidget {
  final ArkMovementDetailsData data;
  final ArkMovementDetailsCopy copy;
  final VoidCallback onClose;

  const ArkMovementDetailsView({
    super.key,
    required this.data,
    required this.copy,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return BullScaffold(
      backgroundColor: context.bull.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BullTopBar(title: copy.movementDetailsTitle, onAction: onClose),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(BullSpacing.md),
                child: Column(
                  children: [
                    BullTransactionDirectionBadge(
                      isIncoming: data.incoming ?? false,
                      isSwap: data.incoming == null,
                    ),
                    const Gap(BullSpacing.lg),
                    Semantics(
                      header: true,
                      child: BullText(
                        data.kind,
                        role: BullTextRole.subtitle,
                        fontWeight: FontWeight.w700,
                        color: data.failed ? context.bull.error : null,
                      ),
                    ),
                    BullText(
                      data.amount,
                      role: BullTextRole.headline,
                      fontWeight: FontWeight.w500,
                      color: context.bull.secondary,
                    ),
                    const Gap(BullSpacing.md),
                    BullDetailsTable(
                      items: [
                        for (final row in data.rows)
                          BullDetailsTableItem(
                            label: row.label,
                            displayValue: row.copyValue ?? row.displayValue,
                            copyValue: row.copyValue,
                            copiedMessage: copy.copied,
                            displayWidget: row.copyValue == null
                                ? null
                                : BullText(
                                    row.displayValue,
                                    role: BullTextRole.body,
                                    fontWeight: FontWeight.w500,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                  ),
                          ),
                      ],
                    ),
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

final class ArkMovementDetailRowData {
  final String label;
  final String displayValue;
  final String? copyValue;

  const ArkMovementDetailRowData({
    required this.label,
    required this.displayValue,
    this.copyValue,
  });
}
