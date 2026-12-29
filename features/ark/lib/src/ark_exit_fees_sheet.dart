import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:primitives/primitives.dart';

import 'ark_amount.dart';
import 'ark_summary_box.dart';
import 'domain/ark_failure.dart';
import 'presentation/ark_failure_l10n.dart';

/// Asks the user to accept what the exits under way cost now.
class ArkExitFeesSheet extends StatefulWidget {
  final ArkExitFees fees;
  final Sats exiting;

  /// Until the first of the VTXOs being exited expires.
  final int? blocksLeft;
  final Future<Result<void, ArkFailure>> Function() onApprove;

  const ArkExitFeesSheet({
    super.key,
    required this.fees,
    required this.exiting,
    required this.blocksLeft,
    required this.onApprove,
  });

  static Future<void> show(
    BuildContext context, {
    required ArkExitFees fees,
    required Sats exiting,
    required int? blocksLeft,
    required Future<Result<void, ArkFailure>> Function() onApprove,
  }) => BullBottomSheet.show<void>(
    context: context,
    child: ArkExitFeesSheet(
      fees: fees,
      exiting: exiting,
      blocksLeft: blocksLeft,
      onApprove: onApprove,
    ),
  );

  @override
  State<ArkExitFeesSheet> createState() => _ArkExitFeesSheetState();
}

class _ArkExitFeesSheetState extends State<ArkExitFeesSheet> {
  bool _approving = false;
  bool _dismissed = false;
  ArkFailure? _failure;

  Future<void> _approve() async {
    setState(() {
      _approving = true;
      _failure = null;
    });
    final result = await widget.onApprove();
    if (!mounted || _dismissed) return;
    switch (result) {
      case Ok():
        Navigator.pop(context);
      case Err(:final failure):
        setState(() {
          _approving = false;
          _failure = failure;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = arkLocalizationsOf(context);
    final colors = context.bull;
    final blocks = widget.blocksLeft;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _dismissed = true;
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(BullSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: BullText(
                l10n.exitApproveFeesTitle,
                role: BullTextRole.subtitle,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Gap(BullSpacing.md),
            ArkSummaryBox(
              rows: [
                (
                  label: l10n.exitFeesExiting,
                  value: formatArkObservedSats(context, widget.exiting),
                ),
                (
                  label: l10n.exitFeesAccepted,
                  value: formatArkObservedSats(context, widget.fees.accepted),
                ),
                (
                  label: l10n.exitFeesPaid,
                  value: formatArkObservedSats(context, widget.fees.paid),
                ),
                (
                  label: l10n.exitFeesTotal,
                  value: formatArkObservedSats(context, widget.fees.total),
                ),
                if (blocks != null)
                  (
                    label: l10n.exitFeesExpiry,
                    value: blocks > 0
                        ? arkVtxoAboutBlocks(l10n, blocks)
                        : l10n.vtxosExpired,
                  ),
              ],
            ),
            const Gap(BullSpacing.sm),
            BullText(
              l10n.exitFeesNote,
              role: BullTextRole.label,
              color: colors.textMuted,
            ),
            if (_failure case final failure?) ...[
              const Gap(BullSpacing.sm),
              Semantics(
                liveRegion: true,
                child: BullText(
                  failure.toTranslated(context),
                  role: BullTextRole.body,
                  color: colors.error,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            const Gap(BullSpacing.md),
            BullButton.primary(
              label: l10n.exitFeesApprove,
              uppercase: true,
              onPressed: _approving ? null : _approve,
            ),
            const Gap(BullSpacing.xs),
            BullButton.secondary(
              label: l10n.exitCancel,
              uppercase: true,
              onPressed: _approving ? null : () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
