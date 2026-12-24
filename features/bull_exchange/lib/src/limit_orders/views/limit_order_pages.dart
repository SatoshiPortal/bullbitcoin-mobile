import 'package:bull_exchange/src/limit_orders/widgets/limit_order_full_value_row.dart';
import 'package:bull_exchange/src/widgets/exchange_no_balance.dart';
import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/exchange_payout_field.dart';
import 'package:bull_exchange/src/limit_orders/domain/entities/limit_order_amount_limits.dart';
import 'package:bull_exchange/src/limit_orders/presentation/limit_order_flow.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/amount_problem_l10n.dart';
import 'package:bull_exchange/src/widgets/exchange_accept_terms.dart';
import 'package:bull_exchange/src/widgets/exchange_amount_field.dart';
import 'package:bull_exchange/src/widgets/flow_option.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAmountPage, ExchangeReviewPage;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show FormatAmount;
import 'package:url_launcher/url_launcher.dart';

typedef LimitEvents = void Function(LimitFlowEvent event);

/// The frame every page of the limit-order flow shares: the title, Back as
/// an event, a loading bar while [busy], the body and the bottom actions.
class LimitPageFrame extends StatelessWidget {
  const LimitPageFrame({
    super.key,
    required this.onEvent,
    required this.body,
    this.bottom = const [],
    this.busy = false,
    this.canGoBack = true,
    this.title,
  });

  /// The top bar title; "Limit orders" unless the page names itself.
  final String? title;
  final LimitEvents onEvent;
  final Widget body;
  final List<Widget> bottom;
  final bool busy;
  final bool canGoBack;

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          BullTopBar(
            title: title ?? context.loc.limitOrdersTitle,
            onBack: canGoBack ? () => onEvent(const LimitBackPressed()) : null,
          ),
          BullFadingLinearProgress(trigger: busy),
          Expanded(
            child: BullKeyboardActions(
              doneText: context.loc.doneButton,
              disableScroll: true,
              nextFocus: false,
              child: body,
            ),
          ),
        ],
      ),
    ),
    bottomNavigationBar: bottom.isEmpty
        ? null
        : SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, widget) in bottom.indexed) ...[
                    if (index > 0) const Gap(12),
                    widget,
                  ],
                ],
              ),
            ),
          ),
  );
}

BullStackAction _act(String label, VoidCallback? onPressed) =>
    BullStackAction(label: label, onPressed: onPressed);

Widget _primary(String label, VoidCallback? onPressed) =>
    BullButton.primary(label: label, uppercase: true, onPressed: onPressed);

class LimitIntroView extends StatelessWidget {
  const LimitIntroView({super.key, required this.onEvent});

  final LimitEvents onEvent;

  @override
  Widget build(BuildContext context) => LimitPageFrame(
    onEvent: onEvent,
    bottom: [
      _primary(
        context.loc.continueButton,
        () => onEvent(const LimitContinuePressed()),
      ),
    ],
    // What a limit order does, as steps (the app's intro style).
    body: BullScrollableColumn(
      padding: const EdgeInsets.symmetric(
        horizontal: BullSpacing.page,
        vertical: BullSpacing.md,
      ),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            context.loc.limitOrdersIntroTitle,
            style: context.bullType.pageTitle,
          ),
        ),
        const Gap(BullSpacing.sm),
        Text(
          context.loc.limitOrdersIntroDescription,
          style: context.bullType.body.copyWith(color: context.bull.textMuted),
        ),
        const Gap(BullSpacing.xl),
        BullSteps(
          steps: [
            BullStep(context.loc.limitOrdersIntroBulletPrice),
            BullStep(context.loc.limitOrdersIntroBulletBalance),
            BullStep(context.loc.limitOrdersIntroBulletExecution),
          ],
        ),
      ],
    ),
  );
}

/// No funded balance: fund the account or leave.
class LimitNoBalanceView extends StatelessWidget {
  const LimitNoBalanceView({
    super.key,
    required this.onEvent,
    required this.onFund,
  });

  final LimitEvents onEvent;
  final VoidCallback onFund;

  @override
  Widget build(BuildContext context) => LimitPageFrame(
    onEvent: onEvent,
    body: Padding(
      padding: const EdgeInsets.all(BullSpacing.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          ExchangeNoBalance(
            title: context.loc.limitOrdersInsufficientBalance,
            message: context.loc.limitOrdersInsufficientBalanceMessage,
            fundLabel: context.loc.limitOrdersFundAccount,
            onFund: onFund,
          ),
        ],
      ),
    ),
  );
}

/// The target price against the rate of the chosen funded currency.
class LimitTargetView extends StatefulWidget {
  const LimitTargetView({
    super.key,
    required this.open,
    required this.target,
    required this.loading,
    required this.onEvent,
    this.switchProblem,
  });

  final LimitOpen open;

  /// The target shown; while [loading] it is the one kept during a switch.
  final PricedTarget target;
  final bool loading;
  final ReadProblem? switchProblem;
  final LimitEvents onEvent;

  @override
  State<LimitTargetView> createState() => _LimitTargetViewState();
}

class _LimitTargetViewState extends State<LimitTargetView> {
  final _price = TextEditingController();
  final _priceFocus = FocusNode();

  @override
  void dispose() {
    _price.removeListener(_typedPrice);
    _price.dispose();
    _priceFocus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _price.addListener(_typedPrice);
  }

  void _typedPrice() {
    if (!_priceFocus.hasFocus) return;
    final price = double.tryParse(_price.text);
    if (price != null && price != widget.target.limitPrice) {
      widget.onEvent(LimitPriceTyped(price));
    }
  }

  void _sync(PricedTarget target) {
    // Reflect the machine's price and discount in the field the user is
    // not editing.
    if (!_priceFocus.hasFocus) {
      final text = target.limitPrice.toStringAsFixed(2);
      if (_price.text != text) _price.text = text;
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final code = target.market.currency.code;
    final onEvent = widget.onEvent;
    final enabled = !widget.loading;
    _sync(target);
    final switchProblem = widget.switchProblem;
    return LimitPageFrame(
      onEvent: onEvent,
      title: context.loc.limitOrdersTargetPrice,
      busy: widget.loading,
      bottom: [
        _primary(
          context.loc.continueButton,
          enabled ? () => onEvent(const LimitContinuePressed()) : null,
        ),
      ],
      // Prototype `ex-limit-price`: the target price as the hero, today's
      // price under it, then how far below it, and the balance that pays.
      body: BullScrollableColumn(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.page,
          vertical: BullSpacing.md,
        ),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullSectionHeader(title: context.loc.limitOrdersTargetTitle),
          const Gap(BullSpacing.sm),
          BullHeroAmountField(
            controller: _price,
            focusNode: _priceFocus,
            code: code,
            decimals: 2,
            readOnly: !enabled,
            semanticsLabel: context.loc.limitOrdersTargetPrice,
            equivalent: context.loc.limitOrdersNow(
              FormatAmount.fiat(target.rate.indexPrice, code),
            ),
            onFlip: null,
          ),
          const Gap(BullSpacing.xl),
          // Prototype `ex-limit-price`: minus, how far below today's price,
          // plus; then the slider with its scale.
          _DiscountControl(
            discount: target.discount,
            enabled: enabled,
            onChanged: (value) => onEvent(LimitDiscountChanged(value)),
          ),
          const Gap(BullSpacing.md),
          BullDropdown<Market>(
            caption: context.loc.exchangePayWith,
            sheetTitle: context.loc.exchangePayWith,
            // The first row: no hairline above (prototype `.list`).
            topDivider: false,
            value: target.market,
            items: [
              for (final market in widget.open.context.fundedMarkets)
                BullPickerItem(
                  value: market,
                  label: exchangeBalanceLabel(
                    context,
                    market.currency.code,
                    widget.open.context.balanceOf(market),
                  ),
                ),
            ],
            onChanged: enabled
                ? (market) => onEvent(LimitCurrencyChosen(market))
                : null,
          ),
          if (switchProblem != null)
            ExchangeAmountProblem(switchProblem.toTranslated(context)),
          const Gap(BullSpacing.sm),
          Text(
            context.loc.limitOrdersTargetCaption,
            style: context.bullType.caption.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the bitcoin goes.
class LimitDestinationView extends StatelessWidget {
  const LimitDestinationView({
    super.key,
    required this.open,
    required this.pick,
    required this.payoutField,
    required this.onEvent,
    required this.onManageDefaultWallets,
  });

  final LimitOpen open;
  final LimitPickState pick;
  final ExchangePayoutField payoutField;
  final LimitEvents onEvent;
  final VoidCallback onManageDefaultWallets;

  bool _selected(DestinationOption option) => switch ((pick, option)) {
    (PickResolving(option: final resolving), _) => resolving == option,
    (
      PickChosen(value: DestinationDefaultWallet(:final rail, :final address)),
      DestinationOptionDefaultWallet(rail: final r, address: final a),
    ) =>
      rail == r && address == a,
    (
      PickChosen(value: DestinationAppWallet(:final walletId)),
      DestinationOptionAppWallet(walletId: final id),
    ) =>
      walletId == id,
    (PickChosen() || PickChoosing() || PickValidating(), _) => false,
  };

  String get _typed => switch (pick) {
    PickChosen(value: DestinationAddress(:final address)) => address,
    PickValidating(:final text) => text,
    PickChoosing(problem: PickTextInvalid(:final text)) => text,
    PickChosen() || PickChoosing() || PickResolving() => '',
  };

  void _choose(DestinationOption option) =>
      onEvent(LimitDestinationChanged(PickChose(option)));

  @override
  Widget build(BuildContext context) {
    final defaults = [
      for (final option in pick.options)
        if (option is DestinationOptionDefaultWallet) option,
    ];
    final apps = [
      for (final option in pick.options)
        if (option is DestinationOptionAppWallet) option,
    ];
    final resolving = pick is PickResolving<DestinationOption, Destination>;
    final problem = switch (pick) {
      PickChoosing(problem: PickTextInvalid()) =>
        context.loc.limitOrdersLightningAddressError,
      PickChoosing(problem: PickResolveFailed()) =>
        context.loc.oopsSomethingWentWrong,
      PickChoosing() ||
      PickResolving() ||
      PickValidating() ||
      PickChosen() => null,
    };
    return LimitPageFrame(
      onEvent: onEvent,
      busy: resolving || pick is PickValidating<DestinationOption, Destination>,
      bottom: [
        _primary(
          context.loc.continueButton,
          pick is PickChosen<DestinationOption, Destination>
              ? () => onEvent(const LimitContinuePressed())
              : null,
        ),
      ],
      // Prototype `ex-buy-sendto`: the default wallets and the user's
      // wallets as rows, then a Lightning address.
      body: BullScrollableColumn(
        padding: const EdgeInsets.symmetric(
          horizontal: BullSpacing.page,
          vertical: BullSpacing.md,
        ),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.loc.exchangeSendBitcoinTo,
            style: context.bullType.pageTitle,
          ),
          const Gap(BullSpacing.xs),
          Text(
            context.loc.limitOrdersWalletDescription,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
          const Gap(BullSpacing.md),
          BullListGroup(
            children: [
              for (final option in defaults)
                flowOption(
                  context,
                  title: limitRailName(context, option.rail),
                  description: context.loc.exchangeYourDefault(
                    bullShortIdentifier(option.address),
                  ),
                  leading: ExchangeRailIcon(option.rail),
                  selected: _selected(option),
                  onTap: () => _choose(option),
                ),
            ],
          ),
          if (apps.isNotEmpty) ...[
            const Gap(BullSpacing.md),
            BullSectionHeader(title: context.loc.limitOrdersYourWalletsTitle),
            BullListGroup(
              children: [
                for (final option in apps)
                  flowOption(
                    context,
                    title: switch (open.context
                        .appWallet(option.walletId)
                        ?.label) {
                      final label? when label.isNotEmpty => label,
                      _ => limitRailName(context, option.rail),
                    },
                    description: limitRailName(context, option.rail),
                    leading: ExchangeRailIcon(option.rail),
                    selected: _selected(option),
                    enabled: !resolving,
                    onTap: () => _choose(option),
                  ),
              ],
            ),
          ],
          const Gap(BullSpacing.md),
          payoutField(
            type: BtcNetwork.lightning,
            value: _typed,
            label: context.loc.limitOrdersLightningAddressLabel,
            hint: context.loc.limitOrdersLightningAddressHint,
            enabled: true,
            onChanged: (text) =>
                onEvent(LimitDestinationChanged(PickTyped(text))),
            onValidated: (_) {},
          ),
          if (problem != null) ExchangeAmountProblem(problem),
          if (defaults.isEmpty && apps.isEmpty) ...[
            const Gap(BullSpacing.md),
            Center(
              child: BullTextLink(
                text: context.loc.limitOrdersManageDefaultWallets,
                onTap: onManageDefaultWallets,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The amount in the target's currency, checked on Continue against the
/// destination rail's limits, the KYC level and the balance.
class LimitAmountView extends StatefulWidget {
  const LimitAmountView({
    super.key,
    required this.state,
    required this.editing,
    required this.onEvent,
  });

  final LimitAmount state;
  final AmountEditing editing;
  final LimitEvents onEvent;

  @override
  State<LimitAmountView> createState() => _LimitAmountViewState();
}

class _LimitAmountViewState extends State<LimitAmountView> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.editing.draft.text,
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _amount.addListener(_typed);
  }

  @override
  void didUpdateWidget(LimitAmountView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final text = widget.editing.draft.text;
    if (text != _amount.text) _amount.text = text;
  }

  void _typed() {
    if (_amount.text == widget.editing.draft.text) return;
    widget.onEvent(LimitAmountChanged(AmountTyped(_amount.text)));
  }

  @override
  void dispose() {
    _amount.removeListener(_typed);
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final market = state.target.market;
    final currency = market.currency;
    final fiat = parseAmountText(widget.editing.draft.text, currency.decimals);
    final problem = widget.editing.problem;
    // Prototype `ex-limit-amount`: what is available on top, the amount
    // and the bitcoin it buys at the target price.
    return ExchangeAmountPage(
      title: context.loc.limitOrdersFiatAmount,
      onBack: () => widget.onEvent(const LimitBackPressed()),
      header: Text(
        context.loc.limitOrdersAvailableBalance(
          FormatAmount.fiat(
            state.open.context.balanceOf(market),
            currency.code,
          ),
        ),
        textAlign: TextAlign.center,
      ),
      amount: BullHeroAmountField(
        controller: _amount,
        focusNode: _focus,
        code: currency.code,
        decimals: currency.decimals,
        semanticsLabel: context.loc.limitOrdersFiatAmount,
        equivalent:
            '≈ ${FormatAmount.btc((fiat ?? 0) / state.target.limitPrice)}',
      ),
      notices: [
        if (problem != null)
          ExchangeAmountProblem(
            limitAmountProblemText(
              context,
              problem,
              state.destination.rail,
              currency.code,
            ),
          ),
      ],
      actionLabel: context.loc.continueButton,
      onAction: fiat == null
          ? null
          : () => widget.onEvent(const LimitContinuePressed()),
    );
  }
}

/// The amount step's problem; the rail limits keep their own texts in
/// bitcoin.
String limitAmountProblemText(
  BuildContext context,
  AmountProblem problem,
  BtcNetwork rail,
  String currency,
) {
  String btc(int sats) =>
      FormatAmount.btc(sats / LimitOrderAmountLimits.satsPerBtc);
  return switch ((problem, rail)) {
    (AmountBelowMinimum(), BtcNetwork.liquid) =>
      context.loc.limitOrdersAmountBelowLiquidMin(
        btc(LimitOrderAmountLimits.minLiquidSats),
      ),
    (AmountBelowMinimum(), BtcNetwork.bitcoin || BtcNetwork.lightning) =>
      context.loc.limitOrdersAmountBelowOnchainMin(
        btc(LimitOrderAmountLimits.minOnChainSats),
      ),
    (AmountAboveMaximum(), _) => context.loc.limitOrdersAmountAboveLightningMax(
      btc(LimitOrderAmountLimits.maxLightningSats),
    ),
    (
      AmountNoRate() ||
          AmountInvalid() ||
          AmountOverBalance() ||
          AmountRefusedByExchange() ||
          AmountKycNeeded(),
      _,
    ) =>
      problem.toTranslated(context, currency),
  };
}

String limitRailName(BuildContext context, BtcNetwork rail) => switch (rail) {
  BtcNetwork.bitcoin => context.loc.limitOrdersWalletBitcoin,
  BtcNetwork.lightning => context.loc.limitOrdersWalletLightning,
  BtcNetwork.liquid => context.loc.limitOrdersWalletLiquid,
};

/// The text of a create that did not take effect: a refusal names its
/// reason.
String limitCreateProblemText(BuildContext context, WriteProblem problem) =>
    switch (problem) {
      WriteProblemRefused(:final reason) => switch (limitOrderRefusalOf(
        reason,
      )) {
        LimitOrderRefusal.maximumActive =>
          context.loc.limitOrdersMaximumActiveError,
        LimitOrderRefusal.invalidAddress =>
          context.loc.limitOrderInvalidAddressError,
        LimitOrderRefusal.other => context.loc.limitOrderCreationError,
      },
      WriteProblemNotSent() ||
      WriteProblemNotApplied() => problem.toTranslated(context),
    };

/// The review, and the create while it runs: the rows the old confirmation
/// showed, the terms link, and what the state allows.
class LimitReviewView extends StatelessWidget {
  const LimitReviewView({
    super.key,
    required this.request,
    required this.check,
    required this.onEvent,
    this.confirm,
  });

  final LimitOrderRequest request;
  final LimitReviewCheck check;

  /// The create, once Confirm was pressed.
  final LimitConfirmState? confirm;
  final LimitEvents onEvent;

  @override
  Widget build(BuildContext context) {
    final code = request.target.market.currency.code;
    final rate = switch (check) {
      ReviewLive(:final rate) || ReviewTargetAbove(:final rate) => rate,
      ReviewChecking() || ReviewCheckFailed() => request.target.rate,
    };
    final confirm = this.confirm;
    void send(LimitFlowEvent event) => onEvent(event);
    final (busy, message, action) = switch (confirm) {
      null => switch (check) {
        ReviewChecking() => (
          true,
          null,
          _act(context.loc.limitOrdersConfirm, null),
        ),
        ReviewLive() => (
          false,
          null,
          _act(
            context.loc.limitOrdersConfirm,
            () => send(const LimitConfirmPressed()),
          ),
        ),
        ReviewTargetAbove() => (
          false,
          context.loc.limitOrderInvalidTargetError,
          _act(context.loc.limitOrdersConfirm, null),
        ),
        ReviewCheckFailed(:final problem) => (
          false,
          problem.toTranslated(context),
          _act(context.loc.retry, () => send(const LimitRetryPressed())),
        ),
      },
      ConfirmConfirming() => (
        true,
        null,
        _act(context.loc.limitOrdersConfirm, null),
      ),
      ConfirmVerifying() => (true, null, null),
      ConfirmWriteRefused(:final refusal) => (
        false,
        refusal.toTranslated(context),
        _act(context.loc.retry, () => send(const LimitRetryPressed())),
      ),
      ConfirmFailed(:final problem) => (
        false,
        limitCreateProblemText(context, problem),
        _act(
          context.loc.limitOrdersConfirm,
          () => send(const LimitConfirmPressed()),
        ),
      ),
      ConfirmUnverified(:final problem) => (
        false,
        '${context.loc.exchangeStepUnverified}\n${problem.toTranslated(context)}',
        _act(
          context.loc.exchangeStepCheckAgain,
          () => send(const LimitRetryPressed()),
        ),
      ),
      ConfirmConfirmed() ||
      ConfirmSessionEnded() ||
      ConfirmLeft() => (true, null, null),
    };
    final canGoBack = switch (confirm) {
      null ||
      ConfirmWriteRefused() ||
      ConfirmFailed() ||
      ConfirmUnverified() => true,
      ConfirmConfirming() ||
      ConfirmVerifying() ||
      ConfirmConfirmed() ||
      ConfirmSessionEnded() ||
      ConfirmLeft() => false,
    };
    final bitcoin = FormatAmount.btc(
      request.amount.fiat / request.target.limitPrice,
    );
    // Prototype `ex-limit-review`: the bitcoin it buys, for what and when,
    // then the order's rows and the terms.
    return PopScope(
      canPop: false,
      child: ExchangeReviewPage(
        title: context.loc.limitOrdersConfirmationTitle,
        onBack: () {
          if (canGoBack) onEvent(const LimitBackPressed());
        },
        busy: busy,
        hero: BullAmountHero(
          amount: '≈ $bitcoin',
          unit: null,
          fiat: context.loc.limitOrdersReviewFor(
            FormatAmount.fiat(request.amount.fiat, code),
            FormatAmount.fiat(request.target.limitPrice, code),
          ),
        ),
        rows: [
          for (final (label, value) in [
            (
              context.loc.limitOrdersYourPrice,
              context.loc.limitOrdersPricePerBtc(
                FormatAmount.fiat(
                  rate.estimatedBuyPrice(request.target.limitPrice),
                  code,
                ),
              ),
            ),
            (context.loc.exchangePayWith, context.loc.exchangeBalanceOf(code)),
          ])
            BullDetailsTableItem(
              label: label,
              displayValue: value,
              mutedLabel: true,
            ),
          limitOrderFullValueRow(
            context,
            context.loc.exchangeSendTo,
            request.destination.address,
          ),
          BullDetailsTableItem(
            label: context.loc.limitOrdersOpenUntil,
            displayValue: context.loc.limitOrdersOpenUntilValue,
            mutedLabel: true,
          ),
        ],
        caption: Text(context.loc.limitOrdersYourPriceCaption),
        footerNote: ExchangeAcceptTerms(
          sentence: context.loc.limitOrdersAcceptTerms,
          onTap: () => launchUrl(
            Uri.parse(ExchangeDefaults.exchangeTermsAndConditionsLink),
            mode: LaunchMode.inAppBrowserView,
          ),
        ),
        below: [
          // Prototype `.note`: a red line on the left, no fill.
          if (request.amount.overBalance)
            BullNotice(
              body: context.loc.limitOrdersOverBalanceWarning,
              tone: BullNoticeTone.error,
            ),
          if (confirm is ConfirmVerifying)
            ExchangeProgressNotice(context.loc.exchangeStepVerifying),
          if (message != null) ExchangeAmountProblem(message),
        ],
        action: action ?? _act(context.loc.limitOrdersConfirm, null),
      ),
    );
  }
}

class LimitDoneView extends StatelessWidget {
  const LimitDoneView({super.key, required this.order, required this.onEvent});

  final LimitOrder order;
  final LimitEvents onEvent;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onEvent(const LimitDonePressed());
    },
    // Prototype `ex-limit-done`: no bar; the state, the title and what the
    // order does from the left edge, the way out pinned to the bottom.
    child: BullPageShell(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Gap(BullSpacing.xxl),
          const LimitWaitingStatus(),
          const Gap(BullSpacing.sm),
          Semantics(
            header: true,
            child: Text(
              context.loc.limitOrdersCreatedTitle,
              style: context.bullType.doneTitle.copyWith(
                color: context.bull.text,
              ),
            ),
          ),
          const Gap(BullSpacing.sm),
          Text(
            context.loc.limitOrdersCreatedMessage(
              FormatAmount.fiat(order.fiatAmount, order.currencyCode),
              FormatAmount.fiat(order.limitPrice, order.currencyCode),
            ),
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ],
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullButton.primary(
            label: context.loc.limitOrdersBackToExchange,
            uppercase: true,
            onPressed: () => onEvent(const LimitDonePressed()),
          ),
          const Gap(BullSpacing.sm),
          BullTextLink(
            text: context.loc.limitOrdersViewOrder,
            bold: true,
            uppercase: true,
            textAlign: TextAlign.center,
            onTap: () => onEvent(const LimitViewOrderPressed()),
          ),
        ],
      ),
    ),
  );
}

/// Prototype `.status`: an amber dot and "Waiting for the price", for an
/// order that waits for its target.
class LimitWaitingStatus extends StatelessWidget {
  const LimitWaitingStatus({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const BullStatusDot(tone: BullStatusTone.warning),
      const Gap(BullSpacing.xs),
      Flexible(
        child: Text(
          context.loc.limitOrdersWaiting,
          style: context.bullType.label.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );
}

/// How far below today's price: minus and plus around the percentage, then a
/// slider from 1% to 30% in half steps with its scale.
class _DiscountControl extends StatelessWidget {
  const _DiscountControl({
    required this.discount,
    required this.enabled,
    required this.onChanged,
  });

  static const _min = 1.0;
  static const _max = 30.0;
  static const _step = 0.5;

  final double discount;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final percent = '${discount.toStringAsFixed(1)}%';
    final shown = discount.clamp(_min, _max).toDouble();
    final muted = context.bullType.caption.copyWith(
      color: context.bull.textMuted,
    );
    Widget step(String tooltip, IconData icon, double? next) =>
        IconButton.outlined(
          tooltip: tooltip,
          onPressed: enabled && next != null ? () => onChanged(next) : null,
          icon: BullIcon(icon, size: 20),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            step(
              context.loc.limitOrdersDiscountLess,
              Icons.remove,
              discount - _step >= _min ? discount - _step : null,
            ),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Column(
                  children: [
                    Text(percent, style: context.bullType.compactHeading),
                    Text(
                      context.loc.limitOrdersDiscount,
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                  ],
                ),
              ),
            ),
            step(
              context.loc.limitOrdersDiscountMore,
              BullIcons.add,
              discount + _step <= _max ? discount + _step : null,
            ),
          ],
        ),
        const Gap(BullSpacing.md),
        Slider(
          min: _min,
          max: _max,
          divisions: ((_max - _min) / _step).round(),
          label: percent,
          value: shown,
          onChanged: enabled ? onChanged : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: BullSpacing.md),
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final mark in ['1%', '10%', '20%', '30%'])
                  Text(mark, style: muted),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
