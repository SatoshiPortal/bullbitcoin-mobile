import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_accept_terms.dart';
import 'exchange_full_value_row.dart';
import 'exchange_review_page.dart';

/// Auto-buy introduction and eligibility notice.
final class ExchangeAutoBuyPage extends StatelessWidget {
  final bool restricted;
  final VoidCallback onBack;
  final VoidCallback onTerms;
  final VoidCallback onGetStarted;

  const ExchangeAutoBuyPage({
    this.restricted = false,
    required this.onBack,
    required this.onTerms,
    required this.onGetStarted,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return BullPageShell(
      title: loc.autoBuyTitle,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              loc.autoBuyDescription,
              style: context.bullType.pageTitle,
            ),
          ),
          const Gap(BullSpacing.xl),
          BullSteps(
            steps: [
              BullStep(
                loc.autoBuyStepDeposit,
                caption: loc.autoBuyStepDepositCaption,
              ),
              BullStep(loc.autoBuyStepBuy, caption: loc.autoBuyStepBuyCaption),
              BullStep(
                loc.autoBuyStepSend,
                caption: loc.autoBuyStepSendCaption,
              ),
            ],
          ),
          const Gap(BullSpacing.md),
          Text(
            loc.autoBuyRiskDisclaimer,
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
          ExchangeAcceptTerms(sentence: loc.autoBuyAcceptTerms, onTap: onTerms),
          const Gap(BullSpacing.xs),
          if (restricted)
            BullNotice(
              title: loc.fundExchangeRestrictedTitle,
              body: loc.fundExchangeRestrictedMessage,
              tone: BullNoticeTone.error,
            )
          else
            BullButton.primary(
              uppercase: true,
              label: loc.autoBuyGetStarted,
              onPressed: onGetStarted,
            ),
        ],
      ),
    );
  }
}

final class ExchangeAutoBuyWalletsPage extends StatelessWidget {
  final Widget editor;
  final VoidCallback onBack;

  const ExchangeAutoBuyWalletsPage({
    required this.editor,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    backgroundColor: context.bull.background,
    body: SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BullTopBar(
            title: ExchangeLocalizations.of(context)
                .exchangeBitcoinWalletsTitle,
            onBack: onBack,
          ),
          Expanded(child: editor),
        ],
      ),
    ),
  );
}

/// Reviews the defaults in the same order as the wallet editor.
final class ExchangeAutoBuyReviewPage extends StatelessWidget {
  final String bitcoinAddress;
  final String lightningAddress;
  final String liquidAddress;
  final VoidCallback onBack;
  final VoidCallback? onConfirm;
  final String? confirmLabel;
  final bool busy;
  final String? notice;
  final Widget? problem;

  const ExchangeAutoBuyReviewPage({
    this.bitcoinAddress = '',
    this.lightningAddress = '',
    this.liquidAddress = '',
    required this.onBack,
    required this.onConfirm,
    this.confirmLabel,
    this.busy = false,
    this.notice,
    this.problem,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return ExchangeReviewPage(
      title: loc.autoBuyTitle,
      onBack: onBack,
      busy: busy,
      hero: Semantics(
        header: true,
        child: Text(loc.autoBuyReadyTitle, style: context.bullType.pageTitle),
      ),
      rows: [
        BullDetailsTableItem(
          label: loc.autoBuyWhen,
          displayValue: loc.autoBuyEveryDeposit,
          mutedLabel: true,
        ),
        for (final (rail, address) in [
          (loc.dcaConfirmNetworkBitcoin, bitcoinAddress),
          (loc.dcaConfirmNetworkLightning, lightningAddress),
          (loc.dcaConfirmNetworkLiquid, liquidAddress),
        ])
          if (address.isNotEmpty) ...[
            BullDetailsTableItem(
              label: loc.exchangeSendTo,
              displayValue: loc.autoBuyRailDefault(rail),
              mutedLabel: true,
            ),
            exchangeFullValueRow(context, loc.autoBuyAddress, address),
          ],
      ],
      below: [
        if (!busy)
          Center(
            child: BullTextLink(
              text: loc.dcaManageDefaultWallets,
              bold: true,
              uppercase: true,
              textAlign: TextAlign.center,
              onTap: onBack,
            ),
          ),
        if (notice case final message?)
          Text(message, textAlign: TextAlign.center),
        ?problem,
      ],
      action: BullStackAction(
        label: confirmLabel ?? loc.autoBuyTurnOn,
        onPressed: onConfirm,
      ),
    );
  }
}
