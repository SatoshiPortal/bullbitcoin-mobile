import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';

import '../presentation/ark_claim_recovery_cubit.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_l10n.dart';

class ArkClaimRecoveryScreen extends StatefulWidget {
  final ArkClaimRecoveryCubit cubit;
  const ArkClaimRecoveryScreen({super.key, required this.cubit});
  @override
  State<ArkClaimRecoveryScreen> createState() => _ArkClaimRecoveryScreenState();
}

class _ArkClaimRecoveryScreenState extends State<ArkClaimRecoveryScreen> {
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
  void didUpdateWidget(ArkClaimRecoveryScreen oldWidget) {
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
    final state = widget.cubit.state;
    final selection = switch (state) {
      ArkClaimRecoveryReady(:final selection) ||
      ArkClaimRecoverySubmitting(:final selection) => selection,
      ArkClaimRecoveryFailed(:final lastReview) => lastReview,
      _ => null,
    };
    return ArkClaimRecoveryView(
      data: ArkClaimRecoveryData(
        rows: [
          if (selection != null) ...[
            ArkInformationRowData(
              label: l10n.claimTxid,
              displayValue: selection.summary.txid,
              copyValue: selection.summary.txid,
            ),
            ArkInformationRowData(
              label: l10n.claimDestination,
              displayValue: selection.summary.destination,
            ),
            ArkInformationRowData(
              label: l10n.netInSats,
              displayValue: selection.summary.net.toString(),
            ),
            ArkInformationRowData(
              label: l10n.feeInSats,
              displayValue: selection.summary.fee.toString(),
            ),
            ArkInformationRowData(
              label: l10n.actualVtxos,
              displayValue: selection.operation.actualIds.length.toString(),
            ),
            ArkInformationRowData(
              label: l10n.skippedVtxos,
              displayValue: selection.operation.skippedIds.length.toString(),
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
        copied: l10n.copied,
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
