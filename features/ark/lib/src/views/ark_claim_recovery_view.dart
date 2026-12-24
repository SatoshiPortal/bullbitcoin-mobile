import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:ark_pages/ark_pages.dart'
    show ArkClaimRecoveryCopy, ArkClaimRecoveryData, ArkClaimRecoveryPage;

import '../presentation/ark_claim_recovery_cubit.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_l10n.dart';
import '../ark_amount.dart';
import '../ark_review.dart';

class ArkClaimRecoveryView extends StatefulWidget {
  final ArkClaimRecoveryCubit cubit;
  const ArkClaimRecoveryView({super.key, required this.cubit});
  @override
  State<ArkClaimRecoveryView> createState() => _ArkClaimRecoveryViewState();
}

class _ArkClaimRecoveryViewState extends State<ArkClaimRecoveryView> {
  late StreamSubscription<ArkClaimRecoveryState> _subscription;
  @override
  void initState() {
    super.initState();
    _listen();
    widget.cubit.load();
  }

  void _listen() {
    _subscription = widget.cubit.stream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(ArkClaimRecoveryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cubit != widget.cubit) {
      _subscription.cancel();
      _listen();
      widget.cubit.load();
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final amountsVisible = arkAmountsVisible(context);
    final state = widget.cubit.state;
    final selection = switch (state) {
      ArkClaimRecoveryReady(:final selection) ||
      ArkClaimRecoverySubmitting(:final selection) => selection,
      ArkClaimRecoveryFailed(:final lastReview) => lastReview,
      _ => null,
    };
    return ArkClaimRecoveryPage(
      data: ArkClaimRecoveryData(
        rows: [
          if (selection != null) ...[
            arkReviewCopy(context, l10n.claimTxid, selection.summary.txid),
            ArkReviewAddress(
              label: l10n.claimDestination,
              address: selection.summary.destination,
              network: selection.account.network,
            ),
            arkReviewFees(
              context,
              total: selection.summary.fee,
              lines: [
                (
                  label: l10n.exitClaimFee,
                  value: arkReviewAmount(
                    context,
                    selection.summary.fee,
                    BullAmountSign.debit,
                  ),
                ),
              ],
              explanation: l10n.exitClaimFeeNote,
            ),
            arkReviewRow(
              l10n.actualVtxos,
              selection.operation.actualIds.length.toString(),
            ),
            arkReviewRow(
              l10n.skippedVtxos,
              selection.operation.skippedIds.length.toString(),
            ),
          ],
        ],
        loading:
            state is ArkClaimRecoveryLoading ||
            state is ArkClaimRecoverySubmitting,
        failure: switch (state) {
          ArkClaimRecoveryFailed(:final failure) => failure.toTranslated(
            context,
          ),
          _ => null,
        },
        outcome: switch (state) {
          ArkClaimRecoveryFinished(:final operation) =>
            switch (operation.status) {
              ArkOperationStatus.succeeded => l10n.claimConfirmed,
              ArkOperationStatus.conflicted => l10n.claimConflict,
              ArkOperationStatus.pending => l10n.pendingOperation,
              ArkOperationStatus.failed => l10n.unavailable,
              ArkOperationStatus.prepared ||
              ArkOperationStatus.admitted ||
              ArkOperationStatus.outcomeUnknown => l10n.uncertain,
            },
          _ => null,
        },
      ),
      copy: ArkClaimRecoveryCopy(
        signedClaimRecovery: l10n.signedClaimRecovery,
        reannounceSignedClaim: l10n.reannounceSignedClaim,
        refresh: l10n.refresh,
        loadingLabel: l10n.loading,
      ),
      hero: selection == null
          ? null
          : BullAmountHero(
              amount: amountsVisible
                  ? formatArkSatsMagnitude(context, selection.summary.net)
                  : l10n.hiddenAmount,
              unit: l10n.satsUnit,
              sign: amountsVisible
                  ? BullAmountSign.credit
                  : BullAmountSign.none,
              status: l10n.netInSats,
            ),
      onBack: () => Navigator.pop(context),
      onConfirm:
          state is ArkClaimRecoveryReady || state is ArkClaimRecoverySubmitting
          ? widget.cubit.confirm
          : null,
      onRefresh: widget.cubit.load,
    );
  }
}
