import 'package:bull_ui/bull_ui.dart';

import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryRow,
        TransactionHistoryRowData,
        TransactionHistoryStatusData;

final class ArkActivityData {
  final List<ArkActivityGroupData> groups;

  const ArkActivityData({required this.groups});
}

final class ArkActivityCopy {
  final String empty;
  final String hint;

  const ArkActivityCopy({required this.empty, required this.hint});
}

class ArkActivityPage extends StatelessWidget {
  final ArkActivityData data;
  final ArkActivityCopy copy;
  final ValueChanged<int> onOpen;

  const ArkActivityPage({
    super.key,
    required this.data,
    required this.copy,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    if (data.groups.isEmpty) return _ArkActivityEmpty(copy.empty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in data.groups) ...[
          BullSectionHeader(title: group.label),
          for (final movement in group.rows)
            ArkActivityTile(
              data: movement,
              hint: copy.hint,
              onTap: () => onOpen(movement.index),
            ),
          const Gap(BullSpacing.md),
        ],
      ],
    );
  }
}

class _ArkActivityEmpty extends StatelessWidget {
  final String label;

  const _ArkActivityEmpty(this.label);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: BullSpacing.md),
    child: BullText(
      label,
      role: BullTextRole.body,
      maxLines: 2,
      textAlign: TextAlign.center,
    ),
  );
}

/// One observed movement, styled like the app's transaction row. Tapping
/// opens its details, styled like the app's transaction details.
class ArkActivityTile extends StatelessWidget {
  final ArkActivityRowData data;
  final String hint;
  final VoidCallback onTap;

  const ArkActivityTile({
    super.key,
    required this.data,
    required this.hint,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: data.semantics,
      hint: hint,
      onTap: onTap,
      excludeSemantics: true,
      child: TransactionHistoryRow(
        TransactionHistoryRowData(
          key: ValueKey(data.index),
          direction: TransactionHistoryDirection.transfer,
          networkLabel: '',
          amount: BullText(
            data.amount,
            role: BullTextRole.body,
            fontWeight: FontWeight.w700,
            color: data.credit ? context.bull.success : null,
            textAlign: TextAlign.end,
          ),
          status: TransactionHistoryStatusData(
            data.status,
            isFailed: data.failed,
          ),
          onTap: onTap,
        ),
        title: data.kind,
      ),
    );
  }
}

final class ArkActivityGroupData {
  final String label;
  final List<ArkActivityRowData> rows;

  const ArkActivityGroupData({required this.label, required this.rows});
}

final class ArkActivityRowData {
  final int index;
  final String amount;
  final String kind;
  final String status;
  final String semantics;
  final bool failed;
  final bool credit;

  const ArkActivityRowData({
    required this.index,
    required this.amount,
    required this.kind,
    required this.status,
    required this.semantics,
    required this.failed,
    this.credit = false,
  });
}
