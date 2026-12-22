import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart' show receiveQuotes;
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:atlas/viewer/atlas_payment_destination.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show ListenableBuilder, Navigator;
import 'package:primitives/primitives.dart';

class SwapFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SwapFrame({required this.entry, super.key});

  static const _wallets = <SwapWalletOption<String>>[
    (
      value: 'btc',
      name: 'Secure Bitcoin',
      badge: BullWalletBadgeKind.bitcoin,
      balanceSats: 340000,
    ),
    (
      value: 'liquid',
      name: 'Instant payments',
      badge: BullWalletBadgeKind.liquid,
      balanceSats: 275000,
    ),
  ];

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    initialParentEntryId: 'home-wallet',
    builder: (context) {
      final form = swapDemoForm(AtlasFixtureVariants.of(context, entry.id));
      final session = AtlasWalletScope.of(context);
      void move(String? variant) {
        if (variant != null) {
          AtlasFixtureVariants.select(context, entry.id, variant);
        }
      }

      final from = form.fromLiquid ? 'liquid' : 'btc';
      final to = form.fromLiquid ? 'btc' : 'liquid';
      // Picking a source other than the current one, or the current source as
      // the destination, swaps the pair.
      void pickSource(String wallet) {
        if (wallet != from) move(form.reverse);
      }

      void pickDestination(String wallet) {
        if (wallet != to) move(form.reverse);
      }

      return SwapPage(
        loading: form.quoting,
        transferMode: (
          value: form.external,
          onChanged: (_) => move(form.toggleTransfer),
        ),
        wallets: SwapWalletPairField<String>(
          unit: BitcoinUnit.sats,
          selectedFrom: from,
          fromWallets: _wallets,
          onFromChanged: pickSource,
          showTo: !form.external,
          selectedTo: form.external ? null : to,
          toWallets: form.external ? const [] : _wallets,
          onToChanged: form.external ? null : pickDestination,
          onSwitch: form.external ? null : () => move(form.reverse),
          attachedDestination: form.external
              ? AtlasPaymentDestination(
                  value: form.address,
                  chain: form.fromLiquid
                      ? AtlasDestinationChain.bitcoin
                      : AtlasDestinationChain.liquid,
                  state: switch ((
                    form.quote?.external ?? false,
                    form.address,
                  )) {
                    (true, _) => AtlasDestinationState.recognized,
                    (false, '') => AtlasDestinationState.empty,
                    _ => AtlasDestinationState.invalid,
                  },
                  onClear: () => move(form.clearAddress),
                )
              : null,
        ),
        amount: SwapAmountField(
          canonicalUnit: BitcoinUnit.sats,
          inputText: form.unrecognizedInput
              ? session.swapTypedAmount
              : '${form.amountSats}',
          readOnly: form.quoting,
          defaultCurrencyCode: 'CAD',
          isLiquid: form.fromLiquid,
          isMax: form.max,
          maxLoading: false,
          maxAmountSat: BigInt.from(
            SwapQuoteFixture.maxAmount(form.fromLiquid),
          ),
          currencies: [
            for (final currency in receiveQuotes)
              (
                code: currency.code,
                decimals: currency.decimals,
                price: swapDemoFiatRates[currency.code],
                priceAt: swapDemoQuoteTime,
              ),
          ],
          // An amount a registered variant matches selects it, any other one
          // the neutral variant, which keeps the typed text.
          onEntryChanged: (entry) {
            if (!entry.isEdit) return;
            final typed = entry.sats?.toString() ?? '';
            final registered = form.typed[typed];
            if (registered == null) session.swapTypedAmount = typed;
            move(registered ?? form.unrecognized);
          },
          error: form.error,
        ),
        balance: SwapAvailableBalance(
          unit: BitcoinUnit.sats,
          sats: SwapQuoteFixture.balance(form.fromLiquid),
          loading: false,
          onMax: () => move(form.selectMax),
        ),
        feeMode: (
          value: form.receiveExact,
          onChanged: form.max ? null : (_) => move(form.toggleFeeMode),
        ),
        advanced: form.fromLiquid
            ? null
            : (
                active: !session.swapRbf,
                onPressed: () => SwapAdvancedOptionsContent.show(
                  context,
                  ListenableBuilder(
                    listenable: session,
                    builder: (sheet, _) => SwapAdvancedOptionsContent(
                      rbfEnabled: session.swapRbf,
                      onRbfChanged: (value) => session.swapRbf = value,
                      onSelectCoins: () {},
                      onClose: () => Navigator.pop(sheet),
                    ),
                  ),
                ),
              ),
        onContinue: switch (form.quote) {
          final quote? when !form.quoting => () => AtlasLink.follow(
            context,
            AtlasNavigationAction.confirmSwap,
            extra: quote.withRbf(session.swapRbf),
          ),
          _ => null,
        },
      );
    },
  );
}
