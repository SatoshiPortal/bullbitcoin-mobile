import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/bull_ui.dart' show BullTypographyX;
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

const receiveFixtureSats = 25000;
const _price = 100000.0;
const _copied = 'Copied to clipboard';

// BOLT11-shaped demo, intentionally invalid after replacing the amount.
String receiveInvoicePayload(int sats) =>
    'LNBC${sats * 10}N'
    '1P59TUFASP53YUQAHAHGCT058ZGLXVHEZP9NYZ5FVT2KN2LSL6MG9QGSTS8C72SPP56HYM2DPCYY0878H7Q5H4T30CWCLP9VD0TQPN4DNS0A3MMSPZKH9QDQQXQYP2XQCQZ95RZJQG2N4JLUZ7TY6MN96KRZJE43ZM7YLTTJVCCCG99TMM30S6LM4D6ZZXEYQQ28QQQQQQQQQQQQQQQ9GQ2Y9QYYSGQPMW883KKCLYXPR2U8MG9PL47909YHTT83PJVT3QZ3S9PUYF39VDP4AR7ZU47R4MFAWKC2S99VM292UDX9N3S5FNRJYNGNSXKXN2L60QPN65S0Q';

/// Fixed quote set with USD priced and the other supported markets unpriced.
final receiveQuotes = <ReceiveAmountQuote>[
  for (final (code, decimals) in [
    ('USD', 2),
    ('CAD', 2),
    ('MXN', 2),
    ('CRC', 2),
    ('EUR', 2),
    ('ARS', 2),
    ('COP', 0),
  ])
    (
      code: code,
      decimals: decimals,
      price: code == 'USD' ? _price : null,
      priceAt: code == 'USD' ? DateTime.utc(2026, 12, 16) : null,
    ),
];

ReceiveAmountData receiveFixtureAmount(int sats) => (
  sats: sats,
  fiat: FormatAmount.fiat(ConvertAmount.satsToFiat(sats, _price), 'USD'),
);

Widget receiveFixtureScaffold(
  BuildContext context, {
  required String method,
  required String backEntryId,
  required Widget child,
}) => AtlasAmountPreferences(
  child: ReceiveScaffoldPage(
    title: 'Receive',
    onBack: () => AtlasLink.back(context, fallbackEntryId: backEntryId),
    loading: false,
    networkSelection: ReceiveNetworkPage(
      labels: method == 'Bitcoin'
          ? const {'Bitcoin', 'Lightning'}
          : const {'Lightning', 'Liquid'},
      selectedLabel: method,
      onSelected: (label) {
        if (label == method) return;
        final entry = switch (label) {
          'Bitcoin' => 'receive-bitcoin',
          'Lightning' => 'receive-lightning',
          'Liquid' => 'receive-liquid',
          _ => throw StateError('Unknown receive method: $label'),
        };
        context.replace(AtlasLink.locationOf(entry));
      },
    ),
    child: child,
  ),
);

typedef ReceiveLightningDraft = ({int sats, String note});

class ReceiveAmountFixture extends StatefulWidget {
  const ReceiveAmountFixture({required this.editing, super.key});

  final bool editing;

  @override
  State<ReceiveAmountFixture> createState() => _ReceiveAmountFixtureState();
}

class _ReceiveAmountFixtureState extends State<ReceiveAmountFixture> {
  final _amount = TextEditingController();
  int? _sats;
  String _note = '';
  bool _seeded = false;
  static const _min = 1000;
  static const _max = 1000000;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seeded) return;
    _seeded = true;
    if (widget.editing) {
      final routeExtra = GoRouterState.of(context).extra;
      final draft = routeExtra is ReceiveLightningDraft
          ? routeExtra
          : (sats: receiveFixtureSats, note: 'Lunch');
      _sats = draft.sats;
      _note = draft.note;
      _amount.text = '${draft.sats}';
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sats = _sats;
    return receiveFixtureScaffold(
      context,
      method: 'Lightning',
      backEntryId: widget.editing ? 'receive-lightning-qr' : 'home-wallet',
      child: ReceiveAmountPage(
        amountLabel: 'Amount',
        amountInput: ReceiveAmountField(
          controller: _amount,
          readOnly: false,
          isLiquid: false,
          framed: true,
          defaultCurrencyCode: 'USD',
          currencies: receiveQuotes,
          onEntryChanged: (entry) => setState(() {
            _sats = entry.isValid && entry.text.isNotEmpty
                ? entry.sats?.toInt()
                : null;
          }),
        ),
        limits: 'Min 1,000 sats · Max 1,000,000 sats',
        limitWarning: switch (sats) {
          final int value when value < _min => 'Enter at least 1,000 sats',
          final int value when value > _max =>
            'Enter no more than 1,000,000 sats',
          _ => null,
        },
        settlement: 'Arrives as L-BTC on Liquid.',
        advancedSettings: ReceiveSettingsFixture(
          note: _note,
          onMessageChanged: (message) => setState(() => _note = message),
        ),
        continueLabel: 'Create invoice',
        onContinue: sats != null && sats >= _min && sats <= _max
            ? () {
                final draft = (sats: sats, note: _note);
                final qr = AtlasLink.locationOf('receive-lightning-qr');
                if (!widget.editing) {
                  context.push(qr, extra: draft);
                } else if (context.canPop()) {
                  context.pop(draft);
                } else {
                  context.replace(qr, extra: draft);
                }
              }
            : null,
      ),
    );
  }
}

class ReceiveSettingsFixture extends StatelessWidget {
  const ReceiveSettingsFixture({
    super.key,
    required this.note,
    required this.onMessageChanged,
    this.address,
    this.onNewAddress,
    this.payjoin,
    this.onPayjoinChanged,
  });

  final String note;
  final ValueChanged<String> onMessageChanged;
  final String? address;
  final String Function()? onNewAddress;
  final bool? payjoin;
  final ValueChanged<bool>? onPayjoinChanged;

  @override
  Widget build(BuildContext context) => ReceiveAdvancedSettingsTile(
    label: 'Advanced settings',
    summary: [
      if (payjoin == true) 'Payjoin on',
      if (note.isNotEmpty) 'Message',
    ].join(' · '),
    onPressed: () => ReceiveAdvancedSettingsSheet.show(
      context,
      child: ReceiveSettingsSheetFixture(
        note: note,
        onMessageChanged: onMessageChanged,
        address: address,
        onNewAddress: onNewAddress,
        payjoin: payjoin,
        onPayjoinChanged: onPayjoinChanged,
        onOpenPayjoinSettings: () =>
            AtlasLink.open(context, 'settings-payjoin'),
      ),
    ),
  );
}

class ReceiveSettingsSheetFixture extends StatefulWidget {
  const ReceiveSettingsSheetFixture({
    super.key,
    required this.note,
    required this.onMessageChanged,
    required this.address,
    required this.onNewAddress,
    required this.payjoin,
    required this.onPayjoinChanged,
    required this.onOpenPayjoinSettings,
  });

  final String note;
  final ValueChanged<String> onMessageChanged;
  final String? address;
  final String Function()? onNewAddress;
  final bool? payjoin;
  final ValueChanged<bool>? onPayjoinChanged;
  final VoidCallback onOpenPayjoinSettings;

  @override
  State<ReceiveSettingsSheetFixture> createState() =>
      _ReceiveSettingsSheetFixtureState();
}

class _ReceiveSettingsSheetFixtureState
    extends State<ReceiveSettingsSheetFixture> {
  late final _message = TextEditingController(text: widget.note);
  final _focus = FocusNode();
  late var _address = widget.address;
  late var _enabled = widget.payjoin;
  late var _acknowledged = _enabled == true;

  @override
  void dispose() {
    _message.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReceiveAdvancedSettingsSheet(
    title: 'Advanced settings',
    onClose: () => Navigator.of(context).pop(),
    messageLabel: 'Message to the recipient',
    messageHint: 'Optional, visible to the payer',
    message: _message,
    messageFocus: _focus,
    messageReadOnly: false,
    onMessageChanged: widget.onMessageChanged,
    suggestions: const [],
    payjoin: _enabled == null
        ? null
        : ReceivePayjoinTile(
            topGap: 0,
            title: 'Payjoin',
            subtitle: 'Applies to all your receives',
            enabled: _enabled == true,
            onChanged: (value) async {
              if (value && !_acknowledged) {
                _acknowledged = await _showPayjoinDisclaimer(context);
                if (!_acknowledged || !mounted) return;
              }
              widget.onPayjoinChanged?.call(value);
              setState(() => _enabled = value);
            },
            longPressHint: 'Payjoin settings',
            onLongPress: () {
              Navigator.of(context).pop();
              widget.onOpenPayjoinSettings();
            },
          ),
    newAddress: switch (_address) {
      final address? => ReceiveNewAddressTile(
        title: 'New address',
        address: StringFormatting.truncateMiddle(address),
        onTap: () {
          setState(() => _address = widget.onNewAddress?.call());
          showReceiveCopiedMessage(context, 'New address');
        },
      ),
      null => null,
    },
  );
}

Future<bool> _showPayjoinDisclaimer(BuildContext context) =>
    ReceivePayjoinDisclaimer.show(
      context,
      builder: (dialogContext) => ReceivePayjoinDisclaimer(
        title: 'Payjoin disclaimer',
        privacyExplanation: 'Payjoin is a major privacy gain against blockchain analysis: it breaks the assumption that every input in a transaction belongs to the same person. The trade-off is a risk: accepting a payjoin reveals one of your UTXOs to your counterparty.',
        directoryExplanation: 'If your counterparty uses an older payjoin version (v1) rather than the current one (v2), that same UTXO may also be revealed to the payjoin directory — a third-party relay used to coordinate the payjoin.',
        acceptLabel: 'OK',
        onAccept: () => Navigator.of(dialogContext).pop(true),
      ),
    );

void copyReceiveFixture(BuildContext context, String value) {
  Clipboard.setData(ClipboardData(text: value));
  showReceiveCopiedMessage(context, _copied);
}

void showReceiveFixtureQr(
  BuildContext context, {
  required String data,
  required String caption,
}) => ReceiveEnlargedQrPage.show(
  context,
  builder: (dialogContext) => ReceiveEnlargedQrPage(
    data: data,
    caption: caption,
    closeLabel: 'Close',
    onClose: () => Navigator.of(dialogContext).pop(),
  ),
);

class ReceiveOnchainFixture extends StatefulWidget {
  const ReceiveOnchainFixture({super.key, required this.liquid});

  final bool liquid;

  @override
  State<ReceiveOnchainFixture> createState() => _ReceiveOnchainFixtureState();
}

class _ReceiveOnchainFixtureState extends State<ReceiveOnchainFixture> {
  final _amount = TextEditingController();
  int? _sats;
  String _note = '';
  bool _payjoinEnabled = false;
  bool _fresh = false;

  // Mainnet shape and length, with intentionally invalid checksums.
  String get _address => switch ((widget.liquid, _fresh)) {
    (true, false) => 'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2q',
    (true, true) => 'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2p',
    (false, false) => 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdp',
    (false, true) => 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mda',
  };

  String get _payload {
    final amount = _sats;
    final params = <String, String>{
      if (amount != null && amount > 0)
        'amount': Sats.fromInt(amount).toBitcoinText(BitcoinUnit.btc),
      if (_note.isNotEmpty) 'message': _note,
      if (widget.liquid && ((amount ?? 0) > 0 || _note.isNotEmpty))
        'assetid': AssetConstants.lbtcMainnet,
      if (!widget.liquid && _payjoinEnabled)
        'pj': 'https://payjoin.example.invalid/receive',
    };
    return params.isEmpty
        ? _address
        : Uri(
            scheme: widget.liquid ? 'liquidnetwork' : 'bitcoin',
            path: _address,
            queryParameters: params,
          ).toString();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final liquid = widget.liquid;
    final address = _address;
    final payload = _payload;
    void copyAddress() => copyReceiveFixture(context, payload);
    void openAddress() => ReceiveAddressDetailDialog.show(
      context,
      builder: (dialogContext) {
        void copyAndClose(String value) {
          Navigator.of(dialogContext).pop();
          copyReceiveFixture(context, value);
        }

        return ReceiveAddressDetailDialog(
          data: address,
          clipboardText: payload,
          copy: const (
            title: 'Address',
            addressTab: 'Address',
            paymentUriTab: 'Payment URI',
            copy: 'Tap to copy',
            copyLink: 'Copy link',
            viewInExplorer: 'View in explorer',
          ),
          getExplorerUrl: () async => null,
          onCopy: copyAndClose,
          onCopyLink: copyAndClose,
          onOpenLink: (_) {},
        );
      },
    );

    return receiveFixtureScaffold(
      context,
      method: liquid ? 'Liquid' : 'Bitcoin',
      backEntryId: 'home-wallet',
      child: ReceiveQrPage(
        isLightning: false,
        qrPayload: payload,
        enlargeLabel: 'Enlarge the QR code',
        addressLabel: 'Address',
        addressText: address,
        copyAddressLabel: 'Copy',
        address: ReceiveAddressText(
          address,
          style: context.bullType.body.copyWith(decorationThickness: 1.5),
          onOpen: openAddress,
          onCopy: copyAddress,
        ),
        onOpenAddress: openAddress,
        onCopyAddress: copyAddress,
        onEnlarge: () => showReceiveFixtureQr(
          context,
          data: payload,
          caption:
              '${liquid ? 'Instant payments' : 'Secure Bitcoin'} · ${StringFormatting.truncateMiddle(address)}',
        ),
        amountLabel: 'Amount',
        amountInput: ReceiveAmountField(
          controller: _amount,
          readOnly: false,
          isLiquid: liquid,
          framed: true,
          emptyEquivalent: 'Optional',
          defaultCurrencyCode: 'USD',
          currencies: receiveQuotes,
          onEntryChanged: (entry) {
            if (entry.isValid) setState(() => _sats = entry.sats?.toInt());
          },
        ),
        advancedSettings: ReceiveSettingsFixture(
          note: _note,
          onMessageChanged: (message) => setState(() => _note = message),
          address: address,
          onNewAddress: () {
            setState(() {
              _fresh = !_fresh;
              _note = '';
            });
            return _address;
          },
          payjoin: liquid ? null : _payjoinEnabled,
          onPayjoinChanged: (value) => setState(() => _payjoinEnabled = value),
        ),
      ),
    );
  }
}
