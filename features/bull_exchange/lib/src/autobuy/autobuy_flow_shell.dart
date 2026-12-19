import 'dart:async';

import 'package:bull_exchange/src/autobuy/presentation/autobuy_bloc.dart';
import 'package:bull_exchange/src/autobuy/presentation/autobuy_flow.dart';
import 'package:bull_exchange/src/default_wallets/default_wallets_payout_fields.dart';
import 'package:bull_exchange/src/default_wallets/default_wallets_editor.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_accept_terms.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullDetailsTableItem,
        BullNotice,
        BullNoticeTone,
        BullPageShell,
        BullScaffold,
        BullShimmerLine,
        BullSpacing,
        BullStackAction,
        BullStep,
        BullSteps,
        BullTextLink,
        BullThemeX,
        BullTopBar,
        BullTypographyX,
        Gap,
        bullShortIdentifier;
import 'package:bull_ui/pages.dart' show ExchangeReviewPage;
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart'
    show ExchangeAmountProblem;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// What the AutoBuy pages need from the host.
typedef AutoBuyPageHost = ({
  Exchange exchange,
  DefaultWalletsPayoutFields payoutFields,
  Uri terms,
});

/// The AutoBuy flow's one screen: its page is a function of the flow state,
/// Back is an event. The flow leaves once AutoBuy is verified active.
class AutoBuyFlowShell extends StatelessWidget {
  const AutoBuyFlowShell({super.key, required this.host});

  final AutoBuyPageHost host;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<AutoBuyFlowBloc, AutoBuyFlowState>(
      listenWhen: (previous, current) =>
          (current is AutoBuyClosed || current is AutoBuyDone) &&
          previous.runtimeType != current.runtimeType,
      listener: (context, state) {
        if (context.canPop()) {
          context.pop();
        } else {
          BullExchangeNavigation.goToDashboard(context);
        }
      },
      builder: (context, state) {
        final bloc = context.read<AutoBuyFlowBloc>();
        return PopScope(
          canPop: state is AutoBuyClosed || state is AutoBuyDone,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) bloc.add(const AutoBuyBackPressed());
          },
          child: autoBuyPageFor(
            state,
            host: host,
            onEvent: bloc.add,
            onOpenKyc: () => unawaited(
              context
                  .push<void>(BullExchangeNavigation.kycPath)
                  .then((_) => bloc.add(const AutoBuyKycReturned())),
            ),
          ),
        );
      },
    );
  }
}

/// The page of [state].
Widget autoBuyPageFor(
  AutoBuyFlowState state, {
  required AutoBuyPageHost host,
  required void Function(AutoBuyFlowEvent event) onEvent,
  required VoidCallback onOpenKyc,
}) {
  Widget status({
    String Function(BuildContext)? headline,
    String Function(BuildContext)? message,
    bool busy = false,
    bool isError = false,
    List<FlowAction> Function(BuildContext)? actions,
  }) => Builder(
    builder: (context) => FlowStatusView(
      title: context.loc.autoBuyTitle,
      onBack: () => onEvent(const AutoBuyBackPressed()),
      headline: headline?.call(context),
      message: message?.call(context),
      busy: busy,
      isError: isError,
      actions: actions?.call(context) ?? const [],
    ),
  );
  FlowAction back(BuildContext context) => FlowAction(
    context.loc.cancel,
    () => onEvent(const AutoBuyBackPressed()),
    primary: false,
  );
  return switch (state) {
    AutoBuyLoading(load: ContextFailed(:final problem)) => status(
      message: (context) => problem.toTranslated(context),
      isError: true,
      actions: (context) => [
        FlowAction(
          context.loc.retry,
          () => onEvent(const AutoBuyRetryPressed()),
        ),
        back(context),
      ],
    ),
    AutoBuyLoading() => _AutoBuyView(
      title: (context) => context.loc.autoBuyTitle,
      onEvent: onEvent,
      body: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullShimmerLine(height: 20),
          BullShimmerLine(height: 20, width: 200),
          BullShimmerLine(height: 20),
        ],
      ),
    ),
    AutoBuyIntro(:final gate) => _IntroStep(
      restricted: switch (gate) {
        RestrictionAllowed() => false,
        RestrictionRestricted() || RestrictionLeft() => true,
      },
      terms: host.terms,
      onEvent: onEvent,
    ),
    AutoBuyKyc() => status(
      headline: (context) => context.loc.sellKycPendingTitle,
      message: (context) => context.loc.sellKycPendingDescription,
      actions: (context) => [
        FlowAction(context.loc.sellCompleteKYC, onOpenKyc),
        back(context),
      ],
    ),
    AutoBuyWallets() => _AutoBuyView(
      title: (context) => context.loc.exchangeBitcoinWalletsTitle,
      onEvent: onEvent,
      body: DefaultWalletsEditor(
        exchange: host.exchange,
        payoutFields: host.payoutFields,
        footerBuilder: (context, wallets, status) => BullButton.primary(
          uppercase: true,
          label: context.loc.continueButton,
          onPressed:
              (!wallets.hasAnyWallet || status.isEditing || status.isSaving)
              ? null
              : () => onEvent(AutoBuyWalletsContinued(wallets)),
        ),
      ),
    ),
    AutoBuyReview(:final wallets, :final alreadyActive) => Builder(
      builder: (context) => _ReviewStep(
        wallets: wallets,
        onEvent: onEvent,
        notice: alreadyActive ? context.loc.autoBuyAlreadyActive : null,
        action: alreadyActive
            ? BullStackAction(
                label: context.loc.doneButton,
                onPressed: () => onEvent(const AutoBuyDonePressed()),
              )
            : BullStackAction(
                label: context.loc.autoBuyTurnOn,
                onPressed: () => onEvent(const AutoBuyActivatePressed()),
              ),
      ),
    ),
    AutoBuyActivating(:final wallets, :final confirm) => Builder(
      builder: (context) {
        final turnOn = BullStackAction(
          label: context.loc.autoBuyTurnOn,
          onPressed: () => onEvent(const AutoBuyActivatePressed()),
        );
        final retry = BullStackAction(
          label: context.loc.retry,
          onPressed: () => onEvent(const AutoBuyRetryPressed()),
        );
        final waiting = BullStackAction(
          label: context.loc.autoBuyTurnOn,
          onPressed: null,
        );
        return switch (confirm) {
          ConfirmConfirming() ||
          ConfirmConfirmed() ||
          ConfirmSessionEnded() ||
          ConfirmLeft() => _ReviewStep(
            wallets: wallets,
            onEvent: onEvent,
            busy: true,
            action: waiting,
          ),
          ConfirmVerifying() => _ReviewStep(
            wallets: wallets,
            onEvent: onEvent,
            busy: true,
            notice: context.loc.exchangeStepVerifying,
            action: waiting,
          ),
          ConfirmWriteRefused(:final refusal) => _ReviewStep(
            wallets: wallets,
            onEvent: onEvent,
            problem: refusal.toTranslated(context),
            action: retry,
          ),
          ConfirmFailed(:final problem) => _ReviewStep(
            wallets: wallets,
            onEvent: onEvent,
            problem: switch (problem) {
              WriteProblemNotApplied() => context.loc.autoBuyUpdateError,
              WriteProblemRefused() ||
              WriteProblemNotSent() => problem.toTranslated(context),
            },
            action: turnOn,
          ),
          ConfirmUnverified(:final problem) => _ReviewStep(
            wallets: wallets,
            onEvent: onEvent,
            problem:
                '${context.loc.exchangeStepUnverified}\n'
                '${problem.toTranslated(context)}',
            action: BullStackAction(
              label: context.loc.exchangeStepCheckAgain,
              onPressed: () => onEvent(const AutoBuyRetryPressed()),
            ),
          ),
        };
      },
    ),
    AutoBuySessionEnded() => status(
      message: (context) => context.loc.exchangeFlowSessionEnded,
      actions: (context) => [
        FlowAction(
          context.loc.closeDialogButton,
          () => onEvent(const AutoBuyDonePressed()),
        ),
      ],
    ),
    AutoBuyDone() || AutoBuyClosed() => status(busy: true),
  };
}

class _AutoBuyView extends StatelessWidget {
  const _AutoBuyView({
    required this.title,
    required this.onEvent,
    required this.body,
  });

  final String Function(BuildContext) title;
  final void Function(AutoBuyFlowEvent event) onEvent;
  final Widget body;

  @override
  Widget build(BuildContext context) => BullScaffold(
    backgroundColor: context.bull.background,
    body: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullTopBar(
            title: title(context),
            onBack: () => onEvent(const AutoBuyBackPressed()),
          ),
          Expanded(child: body),
        ],
      ),
    ),
  );
}

/// Prototype `ex-autobuy`: what auto-buy does, as three steps, the rate
/// caveat, then the terms and Get started.
class _IntroStep extends StatelessWidget {
  const _IntroStep({
    required this.restricted,
    required this.terms,
    required this.onEvent,
  });

  final bool restricted;
  final Uri terms;
  final void Function(AutoBuyFlowEvent event) onEvent;

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: context.loc.autoBuyTitle,
    onBack: () => onEvent(const AutoBuyBackPressed()),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            context.loc.autoBuyDescription,
            style: context.bullType.pageTitle,
          ),
        ),
        const Gap(BullSpacing.xl),
        BullSteps(
          steps: [
            BullStep(
              context.loc.autoBuyStepDeposit,
              caption: context.loc.autoBuyStepDepositCaption,
            ),
            BullStep(
              context.loc.autoBuyStepBuy,
              caption: context.loc.autoBuyStepBuyCaption,
            ),
            BullStep(
              context.loc.autoBuyStepSend,
              caption: context.loc.autoBuyStepSendCaption,
            ),
          ],
        ),
        const Gap(BullSpacing.md),
        Text(
          context.loc.autoBuyRiskDisclaimer,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
        ),
      ],
    ),
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExchangeAcceptTerms(
          sentence: context.loc.autoBuyAcceptTerms,
          onTap: () => launchUrl(terms, mode: LaunchMode.inAppBrowserView),
        ),
        const Gap(BullSpacing.xs),
        // Prototype `.note`: a red line on the left, no fill.
        if (restricted)
          BullNotice(
            title: context.loc.fundExchangeRestrictedTitle,
            body: context.loc.fundExchangeRestrictedMessage,
            tone: BullNoticeTone.error,
          )
        else
          BullButton.primary(
            uppercase: true,
            label: context.loc.autoBuyGetStarted,
            onPressed: () => onEvent(const AutoBuyGetStartedPressed()),
          ),
      ],
    ),
  );
}

/// Prototype `ex-autobuy-review`: when it buys and where the bitcoin goes,
/// a way back to the default wallets, then Turn on.
class _ReviewStep extends StatelessWidget {
  const _ReviewStep({
    required this.wallets,
    required this.onEvent,
    required this.action,
    this.busy = false,
    this.notice,
    this.problem,
  });

  final DefaultWallets wallets;
  final void Function(AutoBuyFlowEvent event) onEvent;
  final BullStackAction action;
  final bool busy;
  final String? notice;
  final String? problem;

  @override
  Widget build(BuildContext context) {
    final notice = this.notice;
    final problem = this.problem;
    // Prototype rows: Send to "Bitcoin · default", then its address, for
    // each default wallet that is set.
    List<BullDetailsTableItem> wallet(String rail, String address) => [
      BullDetailsTableItem(
        label: context.loc.exchangeSendTo,
        displayValue: context.loc.autoBuyRailDefault(rail),
        mutedLabel: true,
      ),
      BullDetailsTableItem(
        label: context.loc.autoBuyAddress,
        displayValue: bullShortIdentifier(address),
        copyValue: address,
        copiedMessage: context.loc.copiedToClipboard,
        mutedLabel: true,
      ),
    ];
    return ExchangeReviewPage(
      title: context.loc.autoBuyTitle,
      onBack: () => onEvent(const AutoBuyBackPressed()),
      busy: busy,
      hero: Semantics(
        header: true,
        child: Text(
          context.loc.autoBuyReadyTitle,
          style: context.bullType.pageTitle,
        ),
      ),
      rows: [
        BullDetailsTableItem(
          label: context.loc.autoBuyWhen,
          displayValue: context.loc.autoBuyEveryDeposit,
          mutedLabel: true,
        ),
        if (wallets.bitcoinAddress.isNotEmpty)
          ...wallet(
            context.loc.dcaConfirmNetworkBitcoin,
            wallets.bitcoinAddress,
          ),
        if (wallets.lightningAddress.isNotEmpty)
          ...wallet(
            context.loc.dcaConfirmNetworkLightning,
            wallets.lightningAddress,
          ),
        if (wallets.liquidAddress.isNotEmpty)
          ...wallet(context.loc.dcaConfirmNetworkLiquid, wallets.liquidAddress),
      ],
      below: [
        if (!busy)
          Center(
            child: BullTextLink(
              text: context.loc.dcaManageDefaultWallets,
              bold: true,
              uppercase: true,
              textAlign: TextAlign.center,
              onTap: () => onEvent(const AutoBuyBackPressed()),
            ),
          ),
        if (notice != null) Text(notice, textAlign: TextAlign.center),
        if (problem != null) ExchangeAmountProblem(problem),
      ],
      action: action,
    );
  }
}
