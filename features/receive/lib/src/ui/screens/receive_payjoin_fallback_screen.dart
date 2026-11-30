import 'package:bull_ui/app_theme.dart';
import 'package:primitives/primitives.dart' show FormatAmount;
import 'package:receive/src/ui/receive_localizations.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:receive/receive.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/presentation/receive_failure_l10n.dart';
import 'package:transactions/routes.dart';
import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullText,
        BullAmount,
        BullButton,
        BullFadingLinearProgress,
        BullTopBar,
        Gap,
        BullTypographyX;

/// Terminal payjoin outcomes that keep their explanation on the receive side:
/// the payment is not shown as a transaction until the original is broadcast,
/// so the details screen cannot yet explain why no payjoin happened. Every
/// other payjoin session hands off to the transaction details screen, whose
/// Status | Details bar shows the payment status and the real transaction.
class ReceivePayjoinFallbackScreen extends StatelessWidget {
  final void Function(BuildContext) openHome;

  const ReceivePayjoinFallbackScreen({super.key, required this.openHome});

  @override
  Widget build(BuildContext context) {
    final isBroadcasting = context.select(
      (ReceiveBloc bloc) => bloc.state.isBroadcastingOriginalTransaction,
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return; // Don't allow back navigation

        openHome(context);
      },
      child: Scaffold(
        appBar: AppBar(
          forceMaterialTransparency: true,
          automaticallyImplyLeading: false,
          flexibleSpace: BullTopBar(
            title: context.loc.receiveTitle,
            onAction: () => openHome(context),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3.0),
            child: BullFadingLinearProgress(
              trigger: isBroadcasting,
              backgroundColor: context.appColors.onPrimary,
              foregroundColor: context.appColors.primary,
            ),
          ),
        ),
        body: const _PayjoinFallbackPage(),
      ),
    );
  }
}

class _PayjoinFallbackPage extends StatelessWidget {
  const _PayjoinFallbackPage();

  @override
  Widget build(BuildContext context) {
    final amountSat = context.select(
      (ReceiveBloc bloc) => bloc.state.payjoin?.amountSat,
    );
    final amountFiat = context.select(
      (ReceiveBloc bloc) => bloc.state.payjoinAmountFiat,
    );
    final fiatCurrencyCode = context.select(
      (ReceiveBloc bloc) => bloc.state.fiatCurrencyCode,
    );
    final payjoinId = context.select(
      (ReceiveBloc bloc) => bloc.state.payjoin?.id,
    );
    // Completed, but NOT via a real payjoin: the plain-broadcast fallback
    // paid the sender instead — declined below the anti-probing minimum, a
    // failed negotiation, or an expiry with no proposal ever exchanged (see
    // PayjoinStatus.aborted). The user explicitly expected a payjoin, so they
    // read why one didn't happen before the transaction details open.
    final isFallbackCompleted = context.select(
      (ReceiveBloc bloc) => bloc.state.payjoin?.isAborted == true,
    );
    // The specific, most informative case: the request was declined solely
    // because its amount fell under the configured anti-probing threshold.
    final isBelowMinimum = context.select(
      (ReceiveBloc bloc) => bloc.state.isPayjoinBelowMinimum,
    );
    // The session's own window closed WITHOUT the counterparty completing it.
    final isExpired = context.select(
      (ReceiveBloc bloc) => bloc.state.payjoin?.status == PayjoinStatus.expired,
    );
    // The single source of truth ReceiveBloc's own action guard agrees with.
    final canManuallyBroadcastOriginal = context.select(
      (ReceiveBloc bloc) => bloc.state.canOfferPayjoinFallback,
    );

    // Keep the content scrollable without intrinsic measurements: BullText and
    // BullButton may contain LayoutBuilder, which cannot provide them.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: .stretch,
              mainAxisAlignment: .spaceEvenly,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      if (isBelowMinimum) ...[
                        BullText(
                          context.loc.receivePayjoinBelowMinimum,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          textAlign: .center,
                        ),
                        const Gap(8),
                        BullText(
                          context.loc.receivePayjoinBelowMinimumSubtext,
                          style: context.bullType.body,
                          color: context.appColors.secondary,
                          maxLines: 4,
                          textAlign: .center,
                        ),
                      ] else if (isFallbackCompleted) ...[
                        BullText(
                          context.loc.receivePayjoinFallbackCompleted,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          textAlign: .center,
                        ),
                        const Gap(8),
                        BullText(
                          context.loc.receivePayjoinFallbackCompletedSubtext,
                          style: context.bullType.body,
                          color: context.appColors.secondary,
                          maxLines: 4,
                          textAlign: .center,
                        ),
                      ] else if (isExpired) ...[
                        BullText(
                          context.loc.receivePayjoinExpired,
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          textAlign: .center,
                        ),
                        const Gap(8),
                        BullText(
                          context.loc.receivePayjoinExpiredSubtext,
                          style: context.bullType.body,
                          color: context.appColors.secondary,
                          maxLines: 4,
                          textAlign: .center,
                        ),
                      ],
                      if (amountSat != null) ...[
                        const Gap(16),
                        BullAmount.signedSats(
                          amountSat,
                          interactive: true,
                          style: context.bullType.headline,
                          textAlign: .center,
                        ),
                        if (amountFiat != null) ...[
                          const Gap(4),
                          BullText(
                            '~${FormatAmount.fiat(amountFiat, fiatCurrencyCode)}',
                            style: context.bullType.body,
                            color: context.appColors.secondary,
                            maxLines: 4,
                            textAlign: .center,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const Gap(64),
                if (isFallbackCompleted && payjoinId != null)
                  BullButton.secondary(
                    label: context.loc.receiveViewDetails,
                    onPressed: () => TransactionsNavigation.goToDetails(
                      context,
                      TransactionDetailsTarget.payjoin(payjoinId),
                      returnHome: true,
                      view: TransactionDetailsView.details,
                    ),
                  )
                else if (canManuallyBroadcastOriginal)
                  const _ReceiveBroadcastPayjoinButton(),
                const Gap(32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReceiveBroadcastPayjoinButton extends StatelessWidget {
  const _ReceiveBroadcastPayjoinButton();

  @override
  Widget build(BuildContext context) {
    final isBroadcasting = context.select(
      (ReceiveBloc bloc) => bloc.state.isBroadcastingOriginalTransaction,
    );
    final broadcastFailure = context.select(
      (ReceiveBloc bloc) => switch (bloc.state.failure) {
        final ReceiveBroadcastOriginalTxFailure failure => failure,
        final ReceiveBroadcastOriginalTxVerificationFailure failure => failure,
        _ => null,
      },
    );
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          Text(
            context.loc.receivePayjoinFailQuestion,
            style: context.bullType.label,
            textAlign: .center,
            maxLines: 2,
          ),
          const Gap(16),
          BullButton.secondary(
            label: context.loc.receivePaymentNormally,
            onPressed: (isBroadcasting)
                ? null
                : () {
                    log.info('Receive payment normally');
                    context.read<ReceiveBloc>().add(
                      const ReceivePayjoinOriginalTxBroadcasted(),
                    );
                  },
          ),
          const Gap(16),
          if (broadcastFailure != null) ...[
            Text(
              broadcastFailure.toTranslated(context),
              style: context.bullType.body.copyWith(
                color: context.appColors.error,
              ),
              textAlign: .center,
            ),
            const Gap(16),
          ],
        ],
      ),
    );
  }
}
