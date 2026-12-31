import 'package:bull_ui/bull_ui.dart';
import 'package:intl/intl.dart';
import 'package:transactions_pages/transactions_pages.dart'
    show
        TransactionHistoryDirection,
        TransactionHistoryRow,
        TransactionHistoryRowData,
        TransactionHistoryStatusData;

import '../generated/l10n/ark_localizations.dart';
import 'ark_amount_text.dart';
import 'ark_l10n.dart' show arkLocalizationsOf;

enum ArkMovementDisplayKind {
  board,
  payment,
  renewal,
  exit,
  lightningReceive,
  unknown,
}

enum ArkMovementDisplayStatus { pending, successful, failed, unknown }

enum ArkMovementFlow { incoming, outgoing, unknown }

final class ArkActivityData {
  final List<ArkActivityRowData> rows;
  final bool hidden;

  const ArkActivityData({required this.rows, required this.hidden});
}

class ArkActivityPage extends StatelessWidget {
  final ArkActivityData data;
  final ValueChanged<int> onOpen;

  const ArkActivityPage({super.key, required this.data, required this.onOpen});

  /// The day heading of [time]: Today, Yesterday, then the date.
  static String _day(
    BuildContext context,
    ArkLocalizations loc,
    DateTime? time,
    DateTime now,
  ) {
    if (time == null) return loc.arkWalletActivityDateUnknown;
    final local = time.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final today = DateTime(now.year, now.month, now.day);
    if (day == today) return loc.arkActivityToday;
    if (day == today.subtract(const Duration(days: 1))) {
      return loc.arkActivityYesterday;
    }
    final locale = Localizations.localeOf(context).toString();
    return day.year == now.year
        ? DateFormat.MMMMd(locale).format(day)
        : DateFormat.yMMMMd(locale).format(day);
  }

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    if (data.rows.isEmpty) {
      return _ArkActivityEmpty(loc.arkWalletActivityEmptyTitle);
    }
    final now = DateTime.now();
    final groups = <String, List<ArkActivityRowData>>{};
    for (final row in data.rows) {
      groups
          .putIfAbsent(_day(context, loc, row.createdAt, now), () => [])
          .add(row);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in groups.entries) ...[
          BullSectionHeader(title: group.key),
          for (final movement in group.value)
            ArkActivityTile(
              data: movement,
              hidden: data.hidden,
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
  final bool hidden;
  final VoidCallback onTap;

  const ArkActivityTile({
    super.key,
    required this.data,
    required this.hidden,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final kind = switch (data.kind) {
      ArkMovementDisplayKind.board => loc.arkMovementBoard,
      ArkMovementDisplayKind.payment => loc.arkMovementPayment,
      ArkMovementDisplayKind.renewal => loc.arkMovementRenewal,
      ArkMovementDisplayKind.exit => loc.arkMovementExit,
      ArkMovementDisplayKind.lightningReceive =>
        loc.arkMovementLightningReceipt,
      ArkMovementDisplayKind.unknown => loc.arkUnknownState,
    };
    final status = switch (data.status) {
      ArkMovementDisplayStatus.pending => loc.arkOperationPending,
      ArkMovementDisplayStatus.successful => loc.arkOperationCompleted,
      ArkMovementDisplayStatus.failed => loc.arkOperationFailed,
      ArkMovementDisplayStatus.unknown => loc.arkUnknownState,
    };
    final displayStatus = switch (data.createdAt) {
      final createdAt?
          when data.status == ArkMovementDisplayStatus.successful =>
        bullTimeOfDay(context, createdAt),
      _ => status,
    };
    final sats = data.sats;
    final sign =
        hidden ||
            sats == null ||
            sats == BigInt.zero ||
            data.status != ArkMovementDisplayStatus.successful
        ? BullAmountSign.none
        : switch (data.direction) {
            ArkMovementFlow.incoming => BullAmountSign.credit,
            ArkMovementFlow.outgoing => BullAmountSign.debit,
            ArkMovementFlow.unknown => BullAmountSign.none,
          };
    final amount = bullSignedAmount(
      arkObservedSatsText(context, sats, hidden: hidden),
      sign,
      locale: Localizations.localeOf(context).toString(),
    );
    return Semantics(
      button: true,
      label: '$amount, $kind, $status',
      hint: loc.arkWalletActivityShowDetails,
      onTap: onTap,
      excludeSemantics: true,
      child: TransactionHistoryRow(
        TransactionHistoryRowData(
          key: ValueKey(data.index),
          direction: TransactionHistoryDirection.transfer,
          networkLabel: '',
          amount: sats == null || hidden
              ? BullText(
                  amount,
                  role: BullTextRole.body,
                  fontWeight: FontWeight.w700,
                  textAlign: TextAlign.end,
                )
              : BullAmountText(
                  amount: bullSignedAmount(
                    arkSatsMagnitude(context, sats),
                    sign,
                    locale: Localizations.localeOf(context).toString(),
                  ),
                  unit: 'sats',
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w700,
                    color: sign == BullAmountSign.credit
                        ? context.bull.success
                        : null,
                  ),
                  textAlign: TextAlign.end,
                  semanticsLabel: amount,
                ),
          status: TransactionHistoryStatusData(
            displayStatus,
            isFailed: data.status == ArkMovementDisplayStatus.failed,
          ),
          onTap: onTap,
        ),
        title: kind,
      ),
    );
  }
}

final class ArkActivityRowData {
  final int index;
  final BigInt? sats;
  final ArkMovementFlow direction;
  final ArkMovementDisplayKind kind;
  final ArkMovementDisplayStatus status;
  final DateTime? createdAt;

  const ArkActivityRowData({
    required this.index,
    required this.sats,
    required this.direction,
    required this.kind,
    required this.status,
    required this.createdAt,
  });
}
