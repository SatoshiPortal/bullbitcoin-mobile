import 'dart:async';

import 'package:ark/ark.dart';
import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';

import '../ark_amount.dart';
import '../ark_payment_progress_policy.dart';
import '../ark_payment_views.dart';
import '../domain/ark_board_preparation.dart';
import '../domain/ark_display_data_port.dart';
import '../domain/ark_failure.dart';
import '../domain/ark_fee_breakdown.dart';
import '../presentation/ark_board_cubit.dart';
import '../presentation/ark_failure_l10n.dart';
import '../presentation/ark_operation_status_l10n.dart';

class ArkBoardView extends StatefulWidget {
  final ArkBoardCubit cubit;
  final VoidCallback onReconcile;
  final ArkDisplayData? displayData;

  /// Leaves the finished flow; without it, the screen just closes.
  final VoidCallback? onClose;

  /// The app's confirmation arrow, for the review header.
  final Widget? confirmIcon;

  /// Reads once whether payment transitions play; they do when absent.
  final Future<bool> Function()? readPaymentAnimations;

  const ArkBoardView({
    super.key,
    this.displayData,
    required this.cubit,
    required this.onReconcile,
    this.onClose,
    this.confirmIcon,
    this.readPaymentAnimations,
  });
  @override
  State<ArkBoardView> createState() => _ArkBoardViewState();
}

class _ArkBoardViewState extends State<ArkBoardView> {
  late StreamSubscription<ArkBoardState> _subscription;

  /// The last state the user could act on. While the cubit is busy the
  /// screen they acted on stays, with progress, instead of a loading page.
  ArkBoardState? _settled;

  void _settle(ArkBoardState state) {
    if (state is! ArkBoardBusy && state is! ArkBoardPending) _settled = state;
    if (state case ArkBoardReviewed(:final preparation)) {
      _confirmed = preparation;
    }
  }

  /// The review last shown: what the success screen says reached Ark.
  ArkBoardPreparation? _confirmed;
  String? _transitionId;
  bool _showTransition = false;
  // The details view of the Board's Status | Details bar.
  bool _showDetails = false;

  bool _left = false;

  void _close() {
    final close = widget.onClose;
    if (close != null) {
      close();
    } else if (Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  /// A Board whose outcome the app cannot tell yet has no screen of its
  /// own: the flow closes, Ark is refreshed, and a snackbar says so. The
  /// app's own check then completes or releases that Board.
  void _leaveIfUnsettled(ArkBoardState state) {
    if (state case ArkBoardEditing(:final failure?)) {
      return _leaveRefused(failure);
    }
    final unsettled = switch (state) {
      ArkBoardPending() => true,
      ArkBoardSubmitted(:final operation) => !_started(operation.status),
      _ => false,
    };
    if (!unsettled || _left) return;
    _left = true;
    final owner = widget.cubit;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Only for the owner that left: never a replacement's handlers.
      if (!mounted || !identical(owner, widget.cubit)) return;
      final l10n = arkLocalizationsOf(context);
      BullSnackBar.show(
        context,
        message: switch (state) {
          ArkBoardSubmitted(:final operation)
              when operation.status != ArkOperationStatus.outcomeUnknown =>
            operation.status.toTranslated(context),
          _ => l10n.boardUncertain,
        },
      );
      widget.onReconcile();
      unawaited(Navigator.maybePop(context));
    });
  }

  /// Refused with nothing held: back to where the amount was typed, saying
  /// why.
  void _leaveRefused(ArkFailure failure) {
    if (_left) return;
    _left = true;
    final owner = widget.cubit;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(owner, widget.cubit)) return;
      BullSnackBar.show(context, message: failure.toTranslated(context));
      unawaited(Navigator.maybePop(context));
    });
  }

  static bool _started(ArkOperationStatus status) => switch (status) {
    ArkOperationStatus.prepared ||
    ArkOperationStatus.admitted ||
    ArkOperationStatus.pending ||
    ArkOperationStatus.succeeded => true,
    ArkOperationStatus.failed ||
    ArkOperationStatus.outcomeUnknown ||
    ArkOperationStatus.conflicted => false,
  };

  bool _current(ArkBoardCubit owner, ArkBoardState rendered) =>
      mounted &&
      identical(owner, widget.cubit) &&
      !owner.isClosed &&
      identical(rendered, owner.state);
  void _listen() {
    final owner = widget.cubit;
    _settled = null;
    // A new owner is a new Board: it may leave once of its own.
    _left = false;
    _settle(owner.state);
    _leaveIfUnsettled(owner.state);
    _subscription = owner.stream.listen((next) {
      if (mounted && identical(owner, widget.cubit)) {
        setState(() {
          _settle(next);
          if (next is ArkBoardReviewed) _showTransition = false;
        });
        _leaveIfUnsettled(next);
      }
    });
  }

  // Null until the preference is read: confirming waits for it, so a payment
  // can never take the animation path against a stored "off".
  bool? _animations;

  Future<void> _readAnimations() async {
    final read = widget.readPaymentAnimations;
    if (read == null) {
      _animations = true;
      return;
    }
    bool value;
    try {
      value = await read();
    } on Object {
      value = true;
    }
    if (mounted) setState(() => _animations = value);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_readAnimations());
    _listen();
  }

  @override
  void didUpdateWidget(ArkBoardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.cubit, widget.cubit)) {
      unawaited(_subscription.cancel());
      _showTransition = false;
      _transitionId = null;
      _showDetails = false;
      _listen();
    }
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }

  Widget _review(
    ArkBoardCubit owner,
    ArkBoardReviewed reviewed, {
    bool busy = false,
  }) {
    final p = reviewed.preparation;
    final display = widget.displayData?.account == owner.config.id
        ? widget.displayData
        : null;
    final defaultSource =
        display != null &&
        display.walletId == p.sourceWalletId &&
        display.walletName is ArkDefaultSourceWallet;
    final sourceName = switch (display) {
      ArkDisplayData(
        :final walletId,
        walletName: ArkNamedSourceWallet(:final name),
      )
          when walletId == p.sourceWalletId && name.trim().isNotEmpty =>
        name,
      _ => null,
    };
    return ArkBoardPage(
      data: ArkBoardData(
        busy: busy,
        hidden: !arkAmountsVisible(context),
        review: ArkBoardReviewData(
          netSats: p.net.value,
          fiat: arkFiat(context, p.net, display?.price),
          retryConfirm: reviewed.failure is ArkReviewExpiredFailure,
          failure: reviewed.failure?.toTranslated(context),
          sourceName: sourceName,
          defaultSourceWallet: defaultSource,
          totalFeeSats: p.totalFee.value,
          minerFeeSats: p.minerFee.value,
          arkFeeSats: p.arkFee.value,
          totalDebitSats: p.sourceDebit.value,
        ),
      ),
      onBack: () => Navigator.pop(context),
      onConfirm: busy || _animations == null
          ? null
          : () {
              if (_current(owner, reviewed)) {
                final submission = owner.confirm();
                if (owner.state is ArkBoardBusy &&
                    reviewed.failure is! ArkReviewExpiredFailure) {
                  setState(() {
                    _transitionId = reviewed.preparation.operationId;
                    _showTransition = _animations == true;
                    _showDetails = false;
                  });
                }
                unawaited(submission);
              }
            },
    );
  }

  /// Like the app's other completed flows: a success check and what
  /// reaches Ark. The Board stays listed in Ark's activity.
  Widget _success(ArkOperation operation) {
    final l10n = arkLocalizationsOf(context);
    final completed =
        operation.status == ArkOperationStatus.succeeded &&
        (_transitionId == null || operation.id == _transitionId);
    final net = _confirmed?.net;
    final fiat = net == null
        ? null
        : arkFiatText(context, net, widget.displayData?.price);
    final colors = context.bull;
    return BullSuccessScreen(
      title: l10n.boardToArk,
      headline: completed ? l10n.boardCompleted : l10n.boardStarted,
      // Done: the success check. Started: under way, not yet a success.
      icon: completed
          ? null
          : ExcludeSemantics(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.surfaceContainerHighest,
                ),
                child: BullIcon(
                  BullIcons.schedule,
                  size: 32,
                  color: colors.textMuted,
                ),
              ),
            ),
      // Like Send's sent screen: the amount large, fiat under it, then
      // what happens next.
      message: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (net != null) ...[
            BullText(
              formatArkObservedSats(context, net),
              role: BullTextRole.headline,
              fontWeight: FontWeight.w700,
              textAlign: TextAlign.center,
            ),
            if (fiat != null) ...[
              const Gap(BullSpacing.xxs),
              BullText(
                '~$fiat',
                role: BullTextRole.body,
                color: colors.textMuted,
                textAlign: TextAlign.center,
              ),
            ],
          ],
          if (!completed) ...[
            const Gap(BullSpacing.lg),
            Text(
              l10n.boardStartedMessage,
              style: context.bullType.label.copyWith(color: colors.textMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
      onClose: _close,
    );
  }

  /// The Status | Details frame of a started Board, with the facts its review
  /// showed as the details. Its status view is given by the caller.
  Widget _views(
    Widget status,
    ArkOperation? operation, [
    ArkConfirmations? confirmations,
  ]) {
    if (_animations != true) return status;
    final confirmed = _confirmed;
    final l10n = context.loc;
    return ArkPaymentViews(
      title: l10n.boardToArk,
      showingStatus: !_showDetails,
      onShowingStatus: (status) {
        if (mounted) setState(() => _showDetails = !status);
      },
      detailsBack: () {
        if (mounted) setState(() => _showDetails = false);
      },
      onClose: _showTransition ? _close : null,
      details: [
        if (confirmed != null) ...[
          ArkReviewFact(
            label: l10n.movementFromWallet,
            value: _boardSourceName(context, confirmed, widget.displayData),
          ),
          ArkReviewFact(label: l10n.movementToWallet, value: l10n.title),
        ],
        ArkReviewFact(
          label: l10n.movementStatus,
          value: confirmations != null
              ? l10n.boardWaitingForConfirmations
              : operation?.status.toTranslated(context) ?? l10n.loading,
        ),
        if (confirmations != null)
          ArkReviewFact(
            label: l10n.confirmations,
            value: l10n.boardConfirmationCount(
              confirmations.current,
              confirmations.required,
            ),
          ),
        if (confirmed != null) ...[
          if (confirmed.minerFee.value > BigInt.zero ||
              confirmed.arkFee.value > BigInt.zero)
            ArkDetailsFee(
              breakdown: ArkFeeBreakdown([
                (kind: ArkFeeKind.network, amount: confirmed.minerFee),
                (kind: ArkFeeKind.boarding, amount: confirmed.arkFee),
              ]),
              afterTotal: [
                BullFeeLine(
                  label: l10n.boardTotalDebit,
                  value: arkDetailsDebit(context, confirmed.sourceDebit),
                ),
              ],
            ),
          ArkReviewFact(
            label: l10n.amountToMove,
            value: arkDetailsDebit(context, confirmed.fundingAmount),
          ),
        ],
      ],
      hero: confirmed == null
          ? null
          : ArkDetailsAmount(
              amount: confirmed.net,
              sign: BullAmountSign.credit,
              price: widget.displayData?.price,
              qualifier: operation?.status == ArkOperationStatus.succeeded
                  ? null
                  : l10n.detailsExpectedCredit,
            ),
      status: status,
    );
  }

  @override
  Widget build(BuildContext context) {
    final owner = widget.cubit;
    final state = owner.state;
    final transitionId = _transitionId;
    if (_showTransition && transitionId != null) {
      final operation = switch (state) {
        ArkBoardSubmitted(:final operation)
            when operation.id == transitionId &&
                operation.kind == ArkOperationKind.board =>
          operation,
        _ => null,
      };
      final phase = switch (operation?.status) {
        ArkOperationStatus.succeeded => BullPaymentPhase.success,
        ArkOperationStatus.failed ||
        ArkOperationStatus.conflicted => BullPaymentPhase.failed,
        _ => BullPaymentPhase.sending,
      };
      void dismiss() {
        if (mounted &&
            identical(owner, widget.cubit) &&
            _transitionId == transitionId) {
          setState(() => _showTransition = false);
        }
      }

      final l10n = arkLocalizationsOf(context);
      // An unknown outcome is not evidence of a broadcast.
      final fundingStatus = switch (operation?.status) {
        ArkOperationStatus.pending ||
        ArkOperationStatus.succeeded ||
        ArkOperationStatus.failed ||
        ArkOperationStatus.conflicted => l10n.operationFundingSent,
        ArkOperationStatus.outcomeUnknown => l10n.operationFundingUnknown,
        _ => l10n.operationSendingFunding,
      };
      final confirmations = switch (state) {
        ArkBoardSubmitted(:final confirmations)
            when operation?.status == ArkOperationStatus.pending =>
          confirmations,
        _ => null,
      };
      final progress = arkPaymentProgress(
        operation?.status,
        pendingState: BullPaymentStepState.broadcast,
        steps: [fundingStatus, l10n.confirmations, l10n.operationCompleted],
        pendingStep: confirmations == null ? 0 : 1,
      );
      final amount = _confirmed?.net;
      return _views(
        BullPaymentTransition(
          network: BullPaymentNetwork.ark,
          phase: phase,
          title: l10n.boardToArk,
          // The confirmations say what a pending Board waits for.
          statusTag: confirmations == null
              ? operation?.status.toTranslated(context)
              : null,
          progress: progress,
          status: phase == BullPaymentPhase.success
              ? l10n.operationCompleted
              : confirmations != null
              ? l10n.boardWaitingForConfirmations
              : operation?.status.toTranslated(context) ?? fundingStatus,
          statusLine: confirmations == null
              ? null
              : l10n.boardConfirmationCount(
                  confirmations.current,
                  confirmations.required,
                ),
          explanation: confirmations == null ? fundingStatus : null,
          useStatusCaption: true,
          amount: amount == null
              ? null
              : BullAmount.statusHero(
                  magnitude: amount,
                  sign: BullAmountSign.none,
                  fiatEquivalent: arkFiatText(
                    context,
                    amount,
                    widget.displayData?.price,
                    approximate: true,
                  ),
                  qualifier: operation?.status == ArkOperationStatus.succeeded
                      ? null
                      : l10n.operationEstimatedNet,
                ),
          onBackdropTap: dismiss,
          onBack: _close,
          onDone: dismiss,
        ),
        operation,
        confirmations,
      );
    }
    switch ((state, _settled)) {
      case (
        ArkBoardBusy() || ArkBoardPending(),
        final ArkBoardReviewed reviewed,
      ):
        return _review(owner, reviewed, busy: true);
      case (ArkBoardEditing() || ArkBoardBusy() || ArkBoardPending(), _):
        return ArkBoardPage(
          data: ArkBoardData(
            busy: false,
            hidden: !arkAmountsVisible(context),
            review: null,
          ),
          onBack: () => Navigator.pop(context),
          onConfirm: null,
        );
      case (final ArkBoardReviewed reviewed, _):
        return _review(owner, reviewed);
      case (ArkBoardSubmitted(:final operation), _):
        if (!_started(operation.status)) {
          // Leaving: the screen acted on stays until the flow closes.
          return switch (_settled) {
            final ArkBoardReviewed reviewed => _review(
              owner,
              reviewed,
              busy: true,
            ),
            _ => const SizedBox.shrink(),
          };
        }
        return _views(_success(operation), operation);
    }
  }
}

String _boardSourceName(
  BuildContext context,
  ArkBoardPreparation preparation,
  ArkDisplayData? display,
) => switch (display) {
  ArkDisplayData(:final walletId, walletName: ArkDefaultSourceWallet())
      when walletId == preparation.sourceWalletId =>
    context.loc.defaultBitcoinWalletLabel,
  ArkDisplayData(:final walletId, walletName: ArkNamedSourceWallet(:final name))
      when walletId == preparation.sourceWalletId && name.trim().isNotEmpty =>
    name,
  _ => context.loc.boardSourceWallet,
};
