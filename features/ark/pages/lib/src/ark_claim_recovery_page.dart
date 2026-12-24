import 'package:bull_ui/bull_ui.dart';

import 'ark_amount_text.dart';
import 'ark_l10n.dart';
import 'ark_review_facts.dart';

final class ArkClaimRecoveryData {
  final List<Widget> rows;
  final bool loading;
  final String? failure;
  final String? outcome;
  final String? claimTxid;
  final BigInt? netSats;
  final bool hidden;

  const ArkClaimRecoveryData({
    required this.rows,
    required this.loading,
    required this.failure,
    required this.outcome,
    this.claimTxid,
    this.netSats,
    required this.hidden,
  });
}

class ArkClaimRecoveryPage extends StatelessWidget {
  final ArkClaimRecoveryData data;
  final VoidCallback onBack;
  final VoidCallback onRefresh;
  final VoidCallback? onConfirm;

  const ArkClaimRecoveryPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onRefresh,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final loc = arkLocalizationsOf(context);
    final rows = [
      if (data.claimTxid case final txid?)
        ArkReviewCopyRow(
          label: loc.claimTxid,
          value: txid,
          copiedMessage: loc.copied,
        ),
      ...data.rows,
    ];
    final showSkeleton = data.loading && rows.isEmpty;
    final refresh = data.failure != null || data.outcome != null;
    final confirm = onConfirm;
    final refreshAction = BullStackAction(
      label: loc.refresh,
      onPressed: onRefresh,
    );
    return BullPageShell(
      title: loc.signedClaimRecovery,
      onBack: onBack,
      progress: data.loading && !showSkeleton
          ? Semantics(
              label: loc.loading,
              liveRegion: true,
              child: const BullFadingLinearProgress(trigger: true),
            )
          : null,
      scrollable: !showSkeleton,
      body: showSkeleton
          ? BullDetailsSkeleton(loadingLabel: loc.loading, actionCount: 1)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (data.netSats case final amount?) ...[
                  BullAmountHero(
                    amount: data.hidden
                        ? loc.hiddenAmount
                        : arkSatsMagnitude(context, amount),
                    unit: loc.satsUnit,
                    sign: data.hidden
                        ? BullAmountSign.none
                        : BullAmountSign.credit,
                    status: loc.netInSats,
                  ),
                  const Gap(BullSpacing.lg),
                ],
                if (rows.isNotEmpty)
                  BullDetailsTable(framed: false, items: rows),
                if (data.failure case final failure?)
                  BullNotice(
                    body: failure,
                    tone: BullNoticeTone.error,
                    tinted: true,
                  ),
                if (data.outcome case final outcome?)
                  BullText(
                    outcome,
                    role: BullTextRole.body,
                    textAlign: TextAlign.center,
                  ),
              ],
            ),
      footer: confirm != null || refresh
          ? confirm != null
                ? BullActionStack(
                    primary: BullStackAction(
                      label: loc.reannounceSignedClaim,
                      onPressed: data.loading ? null : confirm,
                    ),
                    secondary: [if (refresh) refreshAction],
                  )
                : BullActionStack(primary: refreshAction)
          : null,
    );
  }
}
