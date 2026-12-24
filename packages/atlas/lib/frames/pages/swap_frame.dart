import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/receive_fixture.dart' show receiveQuotes;
import 'package:atlas/frames/pages/swap_quote_fixture.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:address_view_pages/address_view_pages.dart'
    show
        PaymentDestinationContent,
        ReceiveAddressDetailDialog,
        ReceiveAddressText;
import 'package:swap_pages/swap_pages.dart'
    show
        SwapAdvancedOptionsContent,
        SwapAmountField,
        SwapAvailableBalance,
        SwapFormErrorContent,
        SwapPage,
        SwapWalletOption,
        SwapWalletPairField;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialLocalizations, StatefulBuilder, TextInputType, TimeOfDay;
import 'package:primitives/primitives.dart';

class SwapFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SwapFrame({required this.entry, super.key});

  @override
  State<SwapFrame> createState() => _SwapFrameState();
}

class _SwapFrameState extends State<SwapFrame> {
  static List<SwapWalletOption<String>> get _wallets => [
    (
      value: 'btc',
      label: 'Secure Bitcoin',
      badge: BullWalletBadgeKind.bitcoin,
      balance: FormatAmount.sats(SwapQuoteFixture.balance(false)),
    ),
    (
      value: 'liquid',
      label: 'Instant payments',
      badge: BullWalletBadgeKind.liquid,
      balance: FormatAmount.sats(SwapQuoteFixture.balance(true)),
    ),
  ];

  final _amount = TextEditingController(text: '125000');
  var _from = 'btc';
  var _to = 'liquid';
  var _exact = false;
  var _max = false;
  var _rbf = true;
  var _amountValid = true;
  var _busy = false;
  String? _creationError;
  String? _conversion;
  var _external = false;
  var _address = '';
  String? _variant;

  bool get _fromLiquid => _from == 'liquid';
  int get _amountSat =>
      Sats.tryParseBitcoin(_amount.text, BitcoinUnit.sats)?.value.toInt() ?? 0;

  void _reverse() {
    final previous = _from;
    _from = _to;
    _to = previous;
    if (_max) {
      _amount.text = '${SwapQuoteFixture.maxAmount(_fromLiquid)}';
    }
    _creationError = null;
  }

  Future<void> _prepare(
    BuildContext context,
    void Function(VoidCallback) refresh,
    SwapQuoteFixture quote,
  ) async {
    if (_busy) return;
    refresh(() {
      _busy = true;
      _creationError = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!context.mounted || !mounted) {
      _busy = false;
      return;
    }
    if (_amountSat != quote.amount ||
        _fromLiquid != quote.fromLiquid ||
        _exact != quote.receiveExact ||
        _rbf != quote.rbf ||
        (_external ? _address.trim() : null) != quote.externalAddress) {
      refresh(() => _busy = false);
      return;
    }
    final problem = switch (quote) {
      SwapQuoteFixture(:final externalAddress, :final fromLiquid)
          when externalAddress != null &&
              externalAddress != SwapQuoteFixture.address(fromLiquid) =>
        'Failed to create swap.',
      SwapQuoteFixture(:final debit, :final fromLiquid)
          when debit > SwapQuoteFixture.balance(fromLiquid) =>
        'Insufficient Funds',
      _ => null,
    };
    refresh(() {
      _busy = false;
      _creationError = problem;
    });
    if (problem == null) {
      context.push(AtlasLink.locationOf('move-swap-confirm'), extra: quote);
    }
  }

  void _openAddress(BuildContext context, String address) =>
      ReceiveAddressDetailDialog.show(
        context,
        builder: (context) {
          void copyAndClose(String value) {
            copyWithFeedback(context, value, 'Copied to clipboard');
            Navigator.pop(context);
          }

          return ReceiveAddressDetailDialog(
            data: address,
            clipboardText: address,
            copy: const (
              title: 'Address',
              addressTab: 'Address',
              paymentUriTab: 'Payment URI',
              copy: 'Tap to copy',
              copyLink: 'Copy link',
              viewInExplorer: 'View in explorer',
            ),
            getExplorerUrl: () async =>
                'https://explorer.example.invalid/address/$address',
            onCopy: copyAndClose,
            onCopyLink: copyAndClose,
            onOpenLink: (_) => Navigator.pop(context),
          );
        },
      );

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
        final liquid = _fromLiquid;
        final variant = AtlasFixtureVariants.of(context, widget.entry.id);
        if (_variant != variant) {
          _variant = variant;
          _external = variant != 'internal';
          _exact = _external && !_max;
          _address = switch (variant) {
            'external-valid' => SwapQuoteFixture.address(liquid),
            'external-invalid' => 'not-an-address',
            _ => '',
          };
          _creationError = null;
        }
        final max = SwapQuoteFixture.maxAmount(liquid);
        final balance = SwapQuoteFixture.balance(liquid);
        final amount = _amountSat;
        final normalizedAddress = _address.trim();
        final recognized =
            normalizedAddress == SwapQuoteFixture.address(liquid);
        final addressKind = liquid ? 'Bitcoin address' : 'Liquid address';
        final amountError = switch (amount) {
          _ when amount > balance => 'Insufficient Funds',
          _ when amount > 0 && amount < SwapQuoteFixture.minimum =>
            'Amount is below minimum swap amount: ${SwapQuoteFixture.minimum} sats',
          _ when amount > SwapQuoteFixture.maximum =>
            'Amount exceeds maximum swap amount: ${SwapQuoteFixture.maximum} sats',
          _ => null,
        };
        return SwapPage(
          title: 'Swap',
          doneLabel: 'Done',
          loading: _busy,
          transferMode: (
            value: _external,
            onChanged: (value) => refresh(() {
              _external = value;
              if (!value) _address = '';
              _exact = value && !_max;
              _creationError = null;
            }),
          ),
          wallets: SwapWalletPairField<String>(
            selectedFrom: _from,
            fromWallets: _wallets,
            fromRequiredMessage: 'Please select a wallet to swap from',
            onFromChanged: (value) => refresh(() {
              if (value != _from) _reverse();
            }),
            showTo: !_external,
            selectedTo: _external ? null : _to,
            toWallets: _external ? const [] : _wallets,
            toRequiredMessage: _external
                ? null
                : 'Please select a wallet to swap to',
            onToChanged: _external
                ? null
                : (value) => refresh(() {
                    if (value != _to) _reverse();
                  }),
            switchTooltip: _external ? null : 'Reverse direction',
            onSwitch: _external ? null : () => refresh(_reverse),
            attachedDestination: _external
                ? PaymentDestinationContent(
                    value: _address,
                    label: null,
                    attachTop: true,
                    hint: 'Enter external wallet address',
                    enabled: true,
                    keyboardType: TextInputType.text,
                    onChanged: (value) => refresh(() {
                      _address = value;
                      _creationError = null;
                    }),
                    pasteLabel: MaterialLocalizations.of(context)
                        .pasteButtonLabel,
                    scanLabel: 'Scan',
                    clearLabel: 'Clear',
                    onPaste: () {},
                    onScan: () {},
                    onClear: () => refresh(() => _address = ''),
                    validAddress: recognized
                        ? ReceiveAddressText(
                            normalizedAddress,
                            style: context.bullType.body,
                            onOpen: () =>
                                _openAddress(context, normalizedAddress),
                            onCopy: () => copyWithFeedback(
                              context,
                              normalizedAddress,
                              'Copied to clipboard',
                            ),
                          )
                        : null,
                    kind: recognized ? addressKind : null,
                    error: normalizedAddress.isEmpty || recognized
                        ? null
                        : 'Please enter a valid $addressKind',
                  )
                : null,
          ),
          amount: SwapAmountField(
            canonicalUnit: BitcoinUnit.sats,
            amountController: _amount,
            readOnly: _busy,
            defaultCurrencyCode: 'CAD',
            isLiquid: liquid,
            isMax: _max,
            maxLoading: false,
            maxAmountSat: BigInt.from(max),
            currencies: [
              for (final currency in receiveQuotes)
                (
                  code: currency.code,
                  decimals: currency.decimals,
                  price: swapDemoFiatRates[currency.code],
                  priceAt: swapDemoQuoteTime,
                ),
            ],
            error: amountError,
            onEntryChanged: (entry) {
              if (_busy || (!entry.isEdit && _amountValid == entry.isValid)) {
                return;
              }
              refresh(() {
                _amountValid = entry.isValid;
                if (!entry.isEdit) return;
                _max = false;
                _creationError = null;
                _conversion = switch (entry) {
                  BullAmountInputValue(
                    :final price?,
                    :final priceAt?,
                    :final text,
                    :final currencyCode,
                  )
                      when entry.isValid && price > 0 =>
                    'You entered $text $currencyCode · rate of ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(priceAt.toLocal()), alwaysUse24HourFormat: true)}',
                  _ => null,
                };
              });
            },
          ),
          balance: SwapAvailableBalance(
            label: 'Available balance',
            balance: FormatAmount.sats(balance),
            maxLabel: 'MAX',
            onMax: () => refresh(() {
              _max = true;
              _exact = false;
              _amountValid = true;
              _creationError = null;
              _conversion = null;
              _amount.text = '$max';
            }),
          ),
          error: switch (_creationError) {
            final message? => SwapFormErrorContent(message: message),
            null => null,
          },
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
                  active: !_rbf,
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
          onContinue:
              _busy || !_amountValid || amountError != null || amount <= 0
              ? null
              : () => _prepare(
                  context,
                  refresh,
                  SwapQuoteFixture(
                    amount: amount,
                    fromLiquid: liquid,
                    receiveExact: _exact,
                    rbf: _rbf,
                    externalAddress: _external ? normalizedAddress : null,
                    conversion: _conversion,
                  ),
                ),
        );
      },
    ),
  );
}
