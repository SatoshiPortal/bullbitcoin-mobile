import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart'
    show AssetImage, MaterialLocalizations, StatefulBuilder, TextInputType;
import 'package:primitives/primitives.dart';

class SwapFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SwapFrame({required this.entry, super.key});

  @override
  State<SwapFrame> createState() => _SwapFrameState();
}

class _SwapFrameState extends State<SwapFrame> {
  static const _wallets = <SwapWalletOption<String>>[
    (
      value: 'btc',
      label: 'Secure Bitcoin',
      logo: AssetImage('assets/logos/bitcoin.png'),
    ),
    (
      value: 'liquid',
      label: 'Instant payments',
      logo: AssetImage('assets/logos/liquid.png'),
    ),
  ];
  final _amount = TextEditingController(text: '125000');
  var _from = 'btc';
  var _to = 'liquid';
  var _exact = false;
  var _max = false;
  var _rbf = true;
  var _matchesQuote = true;
  var _external = false;
  var _address = '';

  void _reverse() {
    final previous = _from;
    _from = _to;
    _to = previous;
    _max = false;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    initialParentEntryId: 'home-wallet',
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        final liquid = _from == 'liquid';
        final max = liquid ? 274500 : 339600;
        return SwapPage(
          title: 'Swap',
          doneLabel: 'Done',
          description: 'Swap Bitcoin seamlessly between your wallets. Only keep funds in the Instant Payment Wallet for day-to-day spending.',
          transferMode: (
            label: _external ? 'External Swap' : 'Internal Swap',
            value: _external,
            onChanged: (value) => refresh(() {
              _external = value;
              if (!value) _address = '';
              _exact = value;
            }),
          ),
          from: SwapWalletField(
            label: 'From',
            selected: _from,
            wallets: _wallets,
            loading: false,
            requiredMessage: 'Please select a wallet to swap from',
            onChanged: (value) => refresh(() {
              if (value != _from) _reverse();
            }),
          ),
          to: _external
              ? SwapExternalDestinationFields(
                  address: PaymentDestinationContent(
                    value: _address,
                    label: 'To',
                    hint: 'Enter external wallet address',
                    enabled: true,
                    keyboardType: TextInputType.text,
                    onChanged: (value) => refresh(() => _address = value),
                    pasteLabel: MaterialLocalizations.of(context)
                        .pasteButtonLabel,
                    scanLabel: 'Scan',
                    clearLabel: 'Clear',
                    onPaste: () {},
                    onScan: () {},
                    onClear: () => refresh(() => _address = ''),
                  ),
                )
              : SwapDestinationFields(
                  reverseTooltip: 'Reverse direction',
                  onReverse: () => refresh(_reverse),
                  wallet: SwapWalletField(
                    label: 'To',
                    selected: _to,
                    wallets: _wallets,
                    loading: false,
                    requiredMessage: 'Please select a wallet to swap to',
                    onChanged: (value) => refresh(() {
                      if (value != _to) _reverse();
                    }),
                  ),
                ),
          amount: SwapAmountField(
            label: 'Amount',
            canonicalUnit: BitcoinUnit.sats,
            amountController: _amount,
            readOnly: false,
            defaultCurrencyCode: 'CAD',
            isLiquid: liquid,
            isMax: _max,
            maxLoading: false,
            maxAmountSat: BigInt.from(max),
            currencies: [
              (
                code: 'CAD',
                decimals: 2,
                price: 100000,
                priceAt: DateTime.utc(2026, 12, 16, 14, 32),
              ),
            ],
            onEntryChanged: (entry) {
              if (!entry.isEdit) return;
              refresh(() {
                _max = false;
                _matchesQuote =
                    entry.isValid && entry.sats == BigInt.from(125000);
              });
            },
          ),
          balance: SwapAvailableBalance(
            label: 'Available balance',
            balance: FormatAmount.sats(liquid ? 275000 : 340000),
            maxLabel: 'MAX',
            onMax: () => refresh(() {
              _max = true;
              _exact = false;
              _matchesQuote = false;
              _amount.text = '$max';
            }),
          ),
          feeMode: (
            label: _exact
                ? 'Receive exact amount'
                : 'Subtract fees from amount',
            value: _exact,
            onChanged: _max ? null : (value) => refresh(() => _exact = value),
          ),
          advanced: liquid
              ? null
              : (
                  label: 'Advanced Options',
                  onPressed: () => SwapAdvancedOptionsContent.show(
                    context,
                    StatefulBuilder(
                      builder: (context, refreshSheet) =>
                          SwapAdvancedOptionsContent(
                            title: 'Advanced Options',
                            closeTooltip: MaterialLocalizations.of(context)
                                .closeButtonTooltip,
                            rbfLabel: 'Replace-by-fee activated',
                            rbfEnabled: _rbf,
                            onRbfChanged: (value) =>
                                refreshSheet(() => _rbf = value),
                            selectCoinsLabel: 'Select coins manually',
                            onSelectCoins: () {},
                            onClose: () => Navigator.pop(context),
                          ),
                    ),
                  ),
                ),
          continueLabel: 'Continue',
          // A deterministic quote cannot stand in for other routes or amounts.
          onContinue: _matchesQuote && !liquid && !_external && !_exact && _rbf
              ? () => AtlasLink.open(context, 'move-swap-confirm')
              : null,
        );
      },
    ),
  );
}
