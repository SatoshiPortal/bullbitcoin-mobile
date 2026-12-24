import 'dart:async';

import 'package:bull_exchange/src/autobuy/presentation/autobuy_bloc.dart';
import 'package:bull_exchange/src/autobuy/presentation/autobuy_flow.dart';
import 'package:bull_exchange/src/default_wallets/default_wallets_payout_fields.dart';
import 'package:bull_exchange/src/default_wallets/default_wallets_editor.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_landing_navigation.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullScaffold, BullShimmerLine, BullStackAction, BullThemeX, BullTopBar;
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeAutoBuyPage,
        ExchangeAutoBuyReviewPage,
        ExchangeAutoBuyWalletsPage,
        ExchangeDefaultWalletsContinueButton;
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
    AutoBuyIntro(:final gate) => ExchangeAutoBuyPage(
      restricted: switch (gate) {
        RestrictionAllowed() => false,
        RestrictionRestricted() || RestrictionLeft() => true,
      },
      onBack: () => onEvent(const AutoBuyBackPressed()),
      onTerms: () => launchUrl(host.terms, mode: LaunchMode.inAppBrowserView),
      onGetStarted: () => onEvent(const AutoBuyGetStartedPressed()),
    ),
    AutoBuyKyc() => status(
      headline: (context) => context.loc.sellKycPendingTitle,
      message: (context) => context.loc.sellKycPendingDescription,
      actions: (context) => [
        FlowAction(context.loc.sellCompleteKYC, onOpenKyc),
        back(context),
      ],
    ),
    AutoBuyWallets() => ExchangeAutoBuyWalletsPage(
      onBack: () => onEvent(const AutoBuyBackPressed()),
      editor: DefaultWalletsEditor(
        exchange: host.exchange,
        payoutFields: host.payoutFields,
        footerBuilder: (context, wallets, status) =>
            ExchangeDefaultWalletsContinueButton(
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
  Widget build(BuildContext context) => ExchangeAutoBuyReviewPage(
    bitcoinAddress: wallets.bitcoinAddress,
    lightningAddress: wallets.lightningAddress,
    liquidAddress: wallets.liquidAddress,
    onBack: () => onEvent(const AutoBuyBackPressed()),
    onConfirm: action.onPressed,
    confirmLabel: action.label,
    busy: busy,
    notice: notice,
    problem: switch (problem) {
      final message? => ExchangeAmountProblem(message),
      null => null,
    },
  );
}
