import 'package:bull_ui/bull_ui.dart';

final class ArkVtxoDetailsData {
  final String amount;
  final String headline;
  final String? warning;
  final String? note;
  final bool noteWarning;
  final bool canRenew;
  final ArkVtxoDetailTone tone;
  final List<ArkVtxoDetailRowData> rows;

  const ArkVtxoDetailsData({
    required this.amount,
    required this.headline,
    required this.warning,
    required this.note,
    required this.noteWarning,
    required this.canRenew,
    required this.tone,
    required this.rows,
  });
}

final class ArkVtxoDetailsCopy {
  final String vtxoDetails;
  final String vtxosRenew;

  const ArkVtxoDetailsCopy({
    required this.vtxoDetails,
    required this.vtxosRenew,
  });
}

class ArkVtxoDetailsPage extends StatelessWidget {
  final ArkVtxoDetailsData data;
  final ArkVtxoDetailsCopy copy;
  final VoidCallback onBack;
  final VoidCallback? onRenew;

  const ArkVtxoDetailsPage({
    super.key,
    required this.data,
    required this.copy,
    required this.onBack,
    required this.onRenew,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final statusColor = switch (data.tone) {
      ArkVtxoDetailTone.expired => colors.error,
      ArkVtxoDetailTone.expiring => colors.warning,
      ArkVtxoDetailTone.locked => colors.textMuted,
      ArkVtxoDetailTone.active => colors.text,
      ArkVtxoDetailTone.other => colors.textMuted,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullTopBar(title: copy.vtxoDetails, onBack: onBack),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.xxs,
              BullSpacing.page,
              BullSpacing.xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (data.warning case final message?) ...[
                  BullText(
                    message,
                    role: BullTextRole.label,
                    color: context.bull.textMuted,
                  ),
                  const Gap(BullSpacing.sm),
                ],

                const Gap(BullSpacing.sm),
                BullText(data.amount, role: BullTextRole.display),
                const Gap(BullSpacing.xxs),
                BullText(
                  data.headline,
                  role: BullTextRole.body,
                  color: statusColor,
                ),
                const Gap(BullSpacing.lg),
                BullDetailsTable(
                  framed: false,
                  items: [
                    for (final row in data.rows)
                      if (row.copyValue case final copyVal?
                          when row.copiedMessage.isNotEmpty)
                        if (row.copyLabel case final copyLbl?)
                          if (row.shareLabel case final shareLbl?)
                            if (row.onShare case final shareFn?)
                              BullDetailsTableItem(
                                label: row.label,
                                displayWidget: BullTextLink(
                                  text: row.displayValue,
                                  textAlign: TextAlign.end,
                                  semanticsLabel:
                                      '${row.label}: ${row.displayValue}',
                                  onTap: () => BullIdentifierSheet.show(
                                    context,
                                    title: row.label,
                                    value: copyVal,
                                    copyLabel: copyLbl,
                                    copiedMessage: row.copiedMessage,
                                    shareLabel: shareLbl,
                                    onShare: shareFn,
                                    explorerLabel: row.explorerLabel,
                                    onExplorer: row.onExplorer,
                                  ),
                                ),
                              )
                            else
                              BullDetailsTableItem(
                                label: row.label,
                                displayWidget: BullCopyValue(
                                  value: copyVal,
                                  text: row.displayValue,
                                  textAlign: TextAlign.end,
                                  semanticsLabel:
                                      '${row.label}: ${row.displayValue}',
                                  copiedMessage: row.copiedMessage,
                                ),
                              )
                          else
                            BullDetailsTableItem(
                              label: row.label,
                              displayWidget: BullCopyValue(
                                value: copyVal,
                                text: row.displayValue,
                                textAlign: TextAlign.end,
                                semanticsLabel:
                                    '${row.label}: ${row.displayValue}',
                                copiedMessage: row.copiedMessage,
                              ),
                            )
                        else
                          BullDetailsTableItem(
                            label: row.label,
                            displayWidget: BullCopyValue(
                              value: copyVal,
                              text: row.displayValue,
                              textAlign: TextAlign.end,
                              semanticsLabel:
                                  '${row.label}: ${row.displayValue}',
                              copiedMessage: row.copiedMessage,
                            ),
                          )
                      else
                        BullDetailsTableItem(
                          label: row.label,
                          displayValue: row.displayValue,
                        ),
                  ],
                ),
                if (data.note case final note?) ...[
                  const Gap(BullSpacing.md),
                  if (data.noteWarning)
                    BullNotice(
                      body: note,
                      tone: data.tone == ArkVtxoDetailTone.expired
                          ? BullNoticeTone.error
                          : BullNoticeTone.warning,
                    )
                  else
                    BullText(
                      note,
                      role: BullTextRole.label,
                      color: context.bull.textMuted,
                    ),
                ],
              ],
            ),
          ),
        ),
        if (data.canRenew)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              BullSpacing.page,
              BullSpacing.sm,
              BullSpacing.page,
              BullSpacing.md,
            ),
            child: BullButton.primary(
              label: copy.vtxosRenew,
              uppercase: true,
              onPressed: onRenew,
            ),
          ),
      ],
    );
  }
}

enum ArkVtxoDetailTone { active, expiring, expired, locked, other }

final class ArkVtxoDetailRowData {
  final String label;
  final String displayValue;
  final String? copyValue;
  final String copiedMessage;
  final String? copyLabel;
  final String? shareLabel;
  final VoidCallback? onShare;
  final String? explorerLabel;
  final VoidCallback? onExplorer;

  const ArkVtxoDetailRowData({
    required this.label,
    required this.displayValue,
    this.copyValue,
    this.copiedMessage = '',
    this.copyLabel,
    this.shareLabel,
    this.onShare,
    this.explorerLabel,
    this.onExplorer,
  });
}
