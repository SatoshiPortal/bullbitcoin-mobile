import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_wallet_session.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart' show receiveQuotes;
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:address_view_pages/address_view_pages.dart'
    show
        AddressViewLocalizations,
        PaymentDestinationContent,
        ReceiveAddressText;
import 'package:bull_ui/bull_ui.dart';
import 'package:coins_pages/coins_pages.dart' show CoinSelectionContent;
import 'package:swap_pages/swap_pages.dart'
    show
        SwapAdvancedOptionsContent,
        SwapAmountField,
        SwapAvailableBalance,
        SwapPage,
        SwapLocalizations,
        SwapWalletOption,
        SwapWalletPairField;
import 'package:material_ui/material_ui.dart'
    show ListenableBuilder, MaterialLocalizations, Navigator, TextInputType;
import 'package:primitives/primitives.dart';
import 'package:silent_pages/silent_pages.dart' show SilentLocalizations;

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
      final variant = AtlasFixtureVariants.of(context, entry.id);
      final form = swapDemoForm(variant);
      final session = AtlasWalletScope.of(context);
      final addressCopy = AddressViewLocalizations.of(context);
      final swapCopy = SwapLocalizations.of(context);
      final silentCopy = SilentLocalizations.of(context);
      final recognized = form.quote?.external == true;
      final address =
          form.address == swapDemoInvalidAddress &&
              session.swapTypedAddress.isNotEmpty
          ? session.swapTypedAddress
          : form.address;
      final kind = form.fromLiquid
          ? addressCopy.exchangeDcaAddressLabelBitcoin
          : addressCopy.exchangeDcaAddressLabelLiquid;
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
              ? PaymentDestinationContent(
                  value: address,
                  label: null,
                  attachTop: true,
                  hint: swapCopy.swapExternalAddressHint,
                  enabled: true,
                  keyboardType: TextInputType.text,
                  onChanged: (text) {
                    session.swapTypedAddress = text;
                    move(form.editAddress?.call(text));
                  },
                  pasteLabel: MaterialLocalizations.of(context)
                      .pasteButtonLabel,
                  scanLabel: silentCopy.silentScan,
                  clearLabel: silentCopy.silentClearButton,
                  onPaste: () {},
                  onScan: () {},
                  onClear: () {
                    session.swapTypedAddress = '';
                    move(form.clearAddress);
                  },
                  validAddress: recognized
                      ? ReceiveAddressText(
                          form.address,
                          style: context.bullType.body,
                          onOpen: () {},
                          onCopy: () {},
                        )
                      : null,
                  kind: recognized ? kind : null,
                  error: recognized || form.address.isEmpty
                      ? null
                      : addressCopy.destinationExpectedType(kind),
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
                      onSelectCoins: () =>
                          _showCoinSelection(sheet, session, form.amountSats),
                      onClose: () => Navigator.pop(sheet),
                    ),
                  ),
                ),
              ),
        onContinue: switch (form.quote) {
          final quote? when !form.quoting => () async {
            if (form.pendingQuote case final pending?) {
              move(pending);
              await Future<void>.delayed(const Duration(milliseconds: 350));
              if (!context.mounted ||
                  AtlasFixtureVariants.latest(context, entry.id) != pending) {
                return;
              }
              move(variant);
            }
            AtlasLink.follow(
              context,
              AtlasNavigationAction.confirmSwap,
              extra: quote.withRbf(session.swapRbf),
            );
          },
          _ => null,
        },
      );
    },
  );

  Future<void> _showCoinSelection(
    BuildContext context,
    AtlasWalletSession session,
    int requested,
  ) {
    final loc = SwapLocalizations.of(context);
    final balance = SwapQuoteFixture.balance(false);
    session.openSwapCoinSelection();
    return SwapAdvancedOptionsContent.show(
      context,
      ListenableBuilder(
        listenable: session,
        builder: (sheet, _) {
          final hidden = session.hideAmounts;
          final selected = session.swapDraftCoinSelected;
          final total = selected ? balance : 0;
          final canSubmit = total >= requested;
          void close() => Navigator.pop(sheet);
          String fiat(int sats) => FormatAmount.fiat(
            ConvertAmount.satsToFiat(sats, swapDemoCadPerBitcoin),
            'CAD',
          );
          return CoinSelectionContent(
            total: hidden ? null : FormatAmount.sats(total),
            totalFiat: hidden ? null : fiat(total),
            coins: [
              (
                id: (txId: 'swap-demo-coin', vout: 0),
                amount: hidden ? null : FormatAmount.sats(balance),
                fiat: hidden ? null : fiat(balance),
                address: swapDemoBitcoinAddress,
                addressType: loc.coinsKeychainReceive,
                selected: selected,
                status: null,
                labels: null,
                onToggle: session.toggleSwapCoin,
              ),
            ],
            copy: (
              title: loc.selectAmountTitle,
              close: loc.closeDialogButton,
              requested: loc.amountRequestedLabel(
                hidden
                    ? CoinSelectionContent.hiddenAmount
                    : FormatAmount.sats(requested),
              ),
              insufficient: loc.sendSelectedUtxosInsufficient,
              address: loc.addressLabel,
              type: loc.typeLabel,
              done: loc.doneButton,
            ),
            showInsufficient: !canSubmit,
            onClose: close,
            onDone: canSubmit
                ? () {
                    session.confirmSwapCoinSelection();
                    close();
                  }
                : null,
          );
        },
      ),
    );
  }
}
