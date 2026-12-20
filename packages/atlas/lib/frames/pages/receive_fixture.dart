import 'dart:async';

import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_payjoin_demo.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullAmountInputValue, BullTypographyX;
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
  required ReceiveNetworkMethod method,
  required ReceiveEntryWallet entryWallet,
  required String backEntryId,
  required Widget child,
}) => ReceiveScaffoldPage(
  onBack: () => AtlasLink.back(context, fallbackEntryId: backEntryId),
  loading: false,
  networkSelection: ReceiveNetworkPage(
    methods: entryWallet.methods,
    selected: method,
    onSelected: (selected) {
      if (selected == method) return;
      final entry = switch (selected) {
        ReceiveNetworkMethod.bitcoin => 'receive-bitcoin',
        ReceiveNetworkMethod.lightning => 'receive-lightning',
        ReceiveNetworkMethod.liquid => 'receive-liquid',
      };
      context.replace(AtlasLink.locationOf(entry), extra: entryWallet);
    },
  ),
  child: child,
);

class ReceiveEntryWallet {
  const ReceiveEntryWallet({
    required this.liquid,
    required this.signsLocally,
    this.walletId,
    this.unselected = false,
  });

  factory ReceiveEntryWallet.selected(DemoWallet wallet) => ReceiveEntryWallet(
    walletId: wallet.id,
    liquid: wallet.liquid,
    signsLocally: !wallet.watchOnly,
  );

  static const bitcoin = ReceiveEntryWallet(liquid: false, signsLocally: true);
  static const instant = ReceiveEntryWallet(liquid: true, signsLocally: true);
  static const home = ReceiveEntryWallet(
    liquid: false,
    signsLocally: true,
    unselected: true,
  );

  final String? walletId;
  final bool liquid;
  final bool signsLocally;
  final bool unselected;

  String get defaultEntry => liquid
      ? (signsLocally ? 'receive-lightning' : 'receive-liquid')
      : 'receive-bitcoin';

  Set<ReceiveNetworkMethod> get methods => unselected
      ? {
          ReceiveNetworkMethod.bitcoin,
          ReceiveNetworkMethod.lightning,
          ReceiveNetworkMethod.liquid,
        }
      : liquid
      ? {
          if (signsLocally) ReceiveNetworkMethod.lightning,
          ReceiveNetworkMethod.liquid,
        }
      : {
          ReceiveNetworkMethod.bitcoin,
          if (signsLocally) ReceiveNetworkMethod.lightning,
        };

  bool get allowsPayjoin => !liquid && signsLocally;
}

typedef ReceiveLightningDraft = ({
  int sats,
  String note,
  ReceiveEntryWallet entryWallet,
});

class ReceiveAmountFixture extends StatefulWidget {
  const ReceiveAmountFixture({super.key});

  @override
  State<ReceiveAmountFixture> createState() => _ReceiveAmountFixtureState();
}

class _ReceiveAmountFixtureState extends State<ReceiveAmountFixture> {
  final _amount = TextEditingController();
  int? _sats;
  String _note = '';
  static const _min = 1000;
  static const _max = 1000000;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sats = _sats;
    final extra = GoRouterState.of(context).extra;
    final entryWallet = extra is ReceiveEntryWallet
        ? extra
        : ReceiveEntryWallet.instant;
    return receiveFixtureScaffold(
      context,
      method: ReceiveNetworkMethod.lightning,
      entryWallet: entryWallet,
      backEntryId: 'home-wallet',
      child: ReceiveAmountPage(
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
        limits: (min: _min, max: _max),
        limitWarning: switch (sats) {
          final int value when value < _min =>
            ReceiveAmountLimitWarning.belowMinimum,
          final int value when value > _max =>
            ReceiveAmountLimitWarning.aboveMaximum,
          _ => null,
        },
        arrivesAsLiquid: entryWallet.liquid || entryWallet.unselected,
        advancedSettings: ReceiveSettingsFixture(
          note: _note,
          onMessageChanged: (message) => setState(() => _note = message),
        ),
        action: ReceiveAmountAction.createInvoice,
        onContinue: sats != null && sats >= _min && sats <= _max
            ? () {
                context.push(
                  AtlasLink.locationOf('receive-lightning-qr'),
                  extra: (sats: sats, note: _note, entryWallet: entryWallet),
                );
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
    this.showPayjoin = false,
  });

  final String note;
  final ValueChanged<String> onMessageChanged;
  final String? address;
  final String Function()? onNewAddress;
  final bool showPayjoin;

  @override
  Widget build(BuildContext context) => ReceiveAdvancedSettingsTile(
    payjoinOn: showPayjoin && AtlasPayjoinScope.of(context).receiveEnabled,
    hasMessage: note.isNotEmpty,
    onPressed: () => ReceiveAdvancedSettingsSheet.show(
      context,
      child: ReceiveSettingsSheetFixture(
        note: note,
        onMessageChanged: onMessageChanged,
        address: address,
        onNewAddress: onNewAddress,
        showPayjoin: showPayjoin,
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
    required this.showPayjoin,
    required this.onOpenPayjoinSettings,
    this.inline = false,
  });

  /// Drawn inside the QR page's "More options", as the app does.
  final bool inline;
  final String note;
  final ValueChanged<String> onMessageChanged;
  final String? address;
  final String Function()? onNewAddress;
  final bool showPayjoin;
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
  String? _messageError;

  // Mirror Labels' NoteValidator without pulling the native storage stack
  // into the web atlas. Only valid, trimmed edits reach the payment request.
  String? _validateMessage(String value) {
    if (value.trim().length > 50) return 'Note must be 50 characters or fewer';
    final forbidden = RegExp(r'''[ùëç{}\[\]<>^*|\\/:;"'`~\n\t\r]''')
        .firstMatch(value);
    if (forbidden == null) return null;
    final character = forbidden.group(0);
    return switch (character) {
      '\n' || '\t' || '\r' => 'Note cannot contain line breaks or tabs',
      _ => 'Note cannot contain the character $character',
    };
  }

  @override
  void dispose() {
    _message.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final payjoin = widget.showPayjoin ? AtlasPayjoinScope.of(context) : null;
    return ReceiveAdvancedSettingsSheet(
      inline: widget.inline,
      title: 'Advanced settings',
      onClose: () => Navigator.of(context).pop(),
      messageLabel: 'Message to the recipient',
      messageHint: 'Optional, visible to the payer',
      message: _message,
      messageFocus: _focus,
      messageReadOnly: false,
      messageError: _messageError,
      onMessageChanged: (value) {
        final error = _validateMessage(value);
        setState(() => _messageError = error);
        if (error == null) widget.onMessageChanged(value.trim());
      },
      suggestions: const [],
      payjoin: payjoin == null
          ? null
          : ReceivePayjoinTile(
              topGap: 0,
              title: 'Payjoin',
              subtitle: 'Applies to all your receives',
              enabled: payjoin.receiveEnabled,
              onChanged: (value) => payjoin.setReceiveEnabled(context, value),
              longPressHint: 'Payjoin settings',
              onLongPress: widget.onOpenPayjoinSettings,
            ),
      newAddress: switch (_address) {
        final _? when widget.inline => ReceiveAddressNumberRow(
          title: 'Address #1',
          path: "m/84'/0'/0'/0/1",
          newAddressLabel: 'New address',
          onNewAddress: () {
            setState(() => _address = widget.onNewAddress?.call());
            showReceiveCopiedMessage(context, 'New address');
          },
        ),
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
}

void copyReceiveFixture(BuildContext context, String value) {
  Clipboard.setData(ClipboardData(text: value));
  showReceiveCopiedMessage(context, _copied);
}

class ReceiveOnchainFixture extends StatefulWidget {
  const ReceiveOnchainFixture({super.key, required this.liquid});

  final bool liquid;

  @override
  State<ReceiveOnchainFixture> createState() => _ReceiveOnchainFixtureState();
}

class _ReceiveOnchainFixtureState extends State<ReceiveOnchainFixture> {
  final _amount = TextEditingController();
  final _confirmedSats = ValueNotifier<int?>(null);
  Timer? _confirmation;
  int? _draftSats;
  bool _amountValid = true;
  String _note = '';
  bool _fresh = false;

  // Mainnet shape and length, with intentionally invalid checksums.
  String get _sampleAddress => switch ((widget.liquid, _fresh)) {
    (true, false) => 'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2q',
    (true, true) => 'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2p',
    (false, false) => 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdp',
    (false, true) => 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mda',
  };

  String _payload(String address, {required bool payjoinEnabled}) {
    final amount = _confirmedSats.value;
    final params = <String, String>{
      if (amount != null && amount > 0)
        'amount': Sats.fromInt(amount).toBitcoinText(BitcoinUnit.btc),
      if (_note.isNotEmpty) 'message': _note,
      if (widget.liquid && ((amount ?? 0) > 0 || _note.isNotEmpty))
        'assetid': AssetConstants.lbtcMainnet,
      if (payjoinEnabled) 'pj': 'https://payjoin.example.invalid/receive',
    };
    return params.isEmpty
        ? address
        : Uri(
            scheme: widget.liquid ? 'liquidnetwork' : 'bitcoin',
            path: address,
            queryParameters: params,
          ).toString();
  }

  @override
  void dispose() {
    _confirmation?.cancel();
    _confirmedSats.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _updateAmount(BullAmountInputValue entry) {
    if (!entry.isEdit) return;
    _confirmation?.cancel();
    final valid =
        entry.isValid && (entry.sats ?? BigInt.zero) <= Sats.maxBitcoinSupply;
    final candidate = valid ? entry.sats?.toInt() : null;
    setState(() {
      _amountValid = valid;
      _draftSats = candidate;
    });
    if (!valid || _amountConfirmed) return;
    _confirmation = Timer(const Duration(milliseconds: 300), () {
      setState(() => _confirmedSats.value = candidate);
    });
  }

  bool get _amountConfirmed => (_draftSats ?? 0) == (_confirmedSats.value ?? 0);

  @override
  Widget build(BuildContext context) {
    final liquid = widget.liquid;
    final extra = GoRouterState.of(context).extra;
    final wallet = extra is ReceiveEntryWallet
        ? extra
        : liquid
        ? ReceiveEntryWallet.instant
        : ReceiveEntryWallet.bitcoin;
    final addresses = demoAddresses(wallet.walletId, receive: true);
    String selectedAddress() {
      if (addresses.isEmpty) return _sampleAddress;
      final nextUnused = addresses.where((address) => !address.used);
      return (_fresh ? nextUnused.lastOrNull : nextUnused.firstOrNull)?.value ??
          addresses.first.value;
    }

    final address = selectedAddress();
    final allowsPayjoin = !liquid && wallet.allowsPayjoin;
    final payjoin =
        allowsPayjoin && AtlasPayjoinScope.of(context).receiveEnabled;
    final payload = _payload(address, payjoinEnabled: payjoin);
    void copyAddress() => copyReceiveFixture(context, payload);
    // As the app: a tap on the address opens it with its copy, link,
    // explorer and share actions, like transaction details.
    void openAddress() => ReceiveAddressSheet.show(
      context,
      // Simulated: the atlas never launches an external app.
      builder: (sheetContext) => ReceiveAddressSheet(
        title: 'Address',
        address: address,
        copyLabel: 'Copy address',
        copiedMessage: _copied,
        request: payload,
        shareLabel: 'Share',
        onShare: () => Navigator.of(sheetContext).pop(),
        explorerLabel: 'View in explorer',
        onExplorer: () => Navigator.of(sheetContext).pop(),
      ),
    );

    String displayQrData() => _amountValid && _amountConfirmed
        ? _payload(address, payjoinEnabled: payjoin)
        : '';

    return receiveFixtureScaffold(
      context,
      method: liquid
          ? ReceiveNetworkMethod.liquid
          : ReceiveNetworkMethod.bitcoin,
      entryWallet: wallet,
      backEntryId: 'home-wallet',
      child: ReceiveQrPage(
        isLightning: false,
        qrPayload: displayQrData(),
        qrLabel: 'QR code',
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
        // As the app: the amount and the settings fold under "More
        // options" (prototype `r-btc-more`).
        openAddressLabel: 'Address',
        moreOptionsLabel: 'More options',
        fewerOptionsLabel: 'Fewer options',
        amountInput: ListenableBuilder(
          listenable: _confirmedSats,
          builder: (context, _) => ReceiveAmountRequestRow(
            sats: _confirmedSats.value,
            addLabel: 'Add amount',
            optionalLabel: 'Optional',
            editLabel: 'Edit',
            onTap: () => ReceiveAmountRequestSheet.show(
              context,
              child: Builder(
                builder: (sheetContext) => ReceiveAmountRequestSheet(
                  title: 'Request an amount',
                  amountInput: ReceiveAmountField(
                    controller: _amount,
                    readOnly: false,
                    isLiquid: liquid,
                    framed: true,
                    emptyEquivalent: 'Optional',
                    defaultCurrencyCode: 'USD',
                    currencies: receiveQuotes,
                    onEntryChanged: _updateAmount,
                    showCurrencyMenu: false,
                  ),
                  doneLabel: 'Done',
                  onDone: () => Navigator.of(sheetContext).pop(),
                ),
              ),
            ),
          ),
        ),
        advancedSettings: ReceiveSettingsSheetFixture(
          inline: true,
          note: _note,
          onMessageChanged: (message) => setState(() => _note = message),
          address: address,
          onNewAddress: () {
            setState(() => _fresh = !_fresh);
            return selectedAddress();
          },
          showPayjoin: allowsPayjoin,
          onOpenPayjoinSettings: () =>
              AtlasLink.open(context, 'settings-payjoin'),
        ),
      ),
    );
  }
}
