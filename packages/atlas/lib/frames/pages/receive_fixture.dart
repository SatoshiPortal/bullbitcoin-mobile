import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_payjoin_demo.dart';
import 'package:atlas/frames/wallet_demo.dart';
import 'package:atlas/viewer/atlas_amount_preview.dart';
import 'package:atlas/viewer/atlas_message_preview.dart';
import 'package:bull_ui/bull_ui.dart' show BullTypographyX;
import 'package:address_view_pages/address_view_pages.dart'
    show ReceiveAddressText;
import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAddressNumberRow,
        ReceiveAddressSheet,
        ReceiveAdvancedSettingsSheet,
        ReceiveAdvancedSettingsTile,
        ReceiveAmountAction,
        ReceiveAmountData,
        ReceiveAmountField,
        ReceiveAmountLimitWarning,
        ReceiveAmountPage,
        ReceiveAmountQuote,
        ReceiveAmountRequestRow,
        ReceiveAmountRequestSheet,
        ReceiveNetworkMethod,
        ReceiveNetworkPage,
        ReceiveNewAddressTile,
        ReceiveNoteError,
        ReceiveNoteTooLong,
        ReceivePayjoinSubtitle,
        ReceivePayjoinTile,
        ReceiveQrPage,
        ReceiveScaffoldPage,
        showReceiveCopiedMessage;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

const receiveFixtureSats = 25000;

/// Mainnet shape and length, with intentionally invalid checksums. The second
/// address is what "New address" rotates to.
const receiveBitcoinAddresses = [
  'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdp',
  'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mda',
];
const receiveLiquidAddresses = [
  'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2q',
  'lq1pqvxwxl7pckz6p4vq0dh7dv8ae3lha97w4wjqls8p508xc2jus85sf3xgkzdkm3qdgmckph0a303qvnfyxsffyszy8s2w5ev5ys93xx0we046p4uqlt2p',
];
const _price = 100000.0;

// BOLT11-shaped demo, intentionally invalid after replacing the amount.
String receiveInvoicePayload(int sats) =>
    'LNBC${sats}0N'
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
  fiat: ConvertAmount.satsToFiat(sats, _price),
  fiatCurrencyCode: 'USD',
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
      AtlasLink.follow(context, switch (selected) {
        ReceiveNetworkMethod.bitcoin =>
          AtlasNavigationAction.openReceiveBitcoin,
        ReceiveNetworkMethod.lightning =>
          AtlasNavigationAction.openReceiveLightning,
        ReceiveNetworkMethod.liquid => AtlasNavigationAction.openReceiveLiquid,
      }, extra: entryWallet);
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

void _inertEntry(Object? _) {}

class ReceiveAmountFixture extends StatelessWidget {
  const ReceiveAmountFixture({super.key});

  static const _min = 1000;
  static const _max = 1000000;

  @override
  Widget build(BuildContext context) {
    final extra = GoRouterState.of(context).extra;
    final entryWallet = extra is ReceiveEntryWallet
        ? extra
        : ReceiveEntryWallet.instant;
    final variant = AtlasFixtureVariants.of(context, 'receive-lightning');
    final (sats, warning) = switch (variant) {
      'empty' => (null, null),
      'below-min' => (500, ReceiveAmountLimitWarning.belowMinimum),
      'above-max' => (2000000, ReceiveAmountLimitWarning.aboveMaximum),
      _ => (receiveFixtureSats, null),
    };
    return receiveFixtureScaffold(
      context,
      method: ReceiveNetworkMethod.lightning,
      entryWallet: entryWallet,
      backEntryId: 'home-wallet',
      child: ReceiveAmountPage(
        amountInput: AtlasAmountPreview(
          key: ValueKey(variant),
          initialSat: sats,
          editable: true,
          builder: (controller) => ReceiveAmountField(
            controller:
                controller ?? (throw StateError('Missing preview controller')),
            readOnly: false,
            isLiquid: false,
            framed: false,
            hero: true,
            defaultCurrencyCode: 'USD',
            currencies: receiveQuotes,
            onEntryChanged: _inertEntry,
          ),
        ),
        limits: (min: _min, max: _max),
        limitWarning: warning,
        arrivesAsLiquid: entryWallet.liquid || entryWallet.unselected,
        advancedSettings: const ReceiveSettingsFixture(),
        action: ReceiveAmountAction.createInvoice,
        onContinue: sats == null || warning != null
            ? null
            : () => AtlasLink.follow(
                context,
                AtlasNavigationAction.continueReceiveLightning,
                extra: (sats: sats, note: 'Lunch', entryWallet: entryWallet),
              ),
      ),
    );
  }
}

class ReceiveSettingsFixture extends StatelessWidget {
  const ReceiveSettingsFixture({super.key});

  @override
  Widget build(BuildContext context) => ReceiveAdvancedSettingsTile(
    payjoinOn: false,
    link: true,
    onPressed: () => ReceiveAdvancedSettingsSheet.show(
      context,
      child: ReceiveSettingsSheetFixture(
        address: null,
        addressIndex: 0,
        onNewAddress: null,
        showPayjoin: false,
        onOpenPayjoinSettings: () => AtlasLink.follow(
          context,
          AtlasNavigationAction.openReceivePayjoinSettings,
        ),
      ),
    ),
  );
}

class ReceiveSettingsSheetFixture extends StatelessWidget {
  const ReceiveSettingsSheetFixture({
    super.key,
    required this.address,
    required this.addressIndex,
    required this.onNewAddress,
    required this.showPayjoin,
    required this.onOpenPayjoinSettings,
    this.note = '',
    this.noteError,
    this.inline = false,
  });

  /// Drawn inside the QR page's "More options", as the app does.
  final bool inline;
  final String? address;
  final int addressIndex;
  final VoidCallback? onNewAddress;
  final bool showPayjoin;
  final VoidCallback onOpenPayjoinSettings;
  final String note;
  final ReceiveNoteError? noteError;

  @override
  Widget build(BuildContext context) {
    final payjoin = showPayjoin ? AtlasPayjoinScope.of(context) : null;
    final rotate = onNewAddress;
    return AtlasMessagePreview(
      key: ValueKey(note),
      text: note,
      builder: (message, focus) => ReceiveAdvancedSettingsSheet(
        inline: inline,
        onClose: () => Navigator.of(context).pop(),
        message: message,
        messageFocus: focus,
        messageReadOnly: false,
        messageError: noteError,
        onMessageChanged: _inertEntry,
        suggestions: const [],
        payjoin: payjoin == null
            ? null
            : ReceivePayjoinTile(
                topGap: 0,
                subtitle: ReceivePayjoinSubtitle.global,
                enabled: payjoin.receiveEnabled,
                onChanged: (value) => payjoin.setReceiveEnabled(context, value),
                onLongPress: onOpenPayjoinSettings,
              ),
        newAddress: switch ((address, rotate)) {
          (final _?, final onTap?) when inline => ReceiveAddressNumberRow(
            addressIndex: addressIndex,
            path: "m/84'/0'/0'/0/$addressIndex",
            onNewAddress: onTap,
          ),
          (final value?, final onTap?) => ReceiveNewAddressTile(
            address: value,
            onTap: onTap,
          ),
          _ => null,
        },
      ),
    );
  }
}

void copyReceiveFixture(BuildContext context, String value) {
  Clipboard.setData(ClipboardData(text: value));
  showReceiveCopiedMessage(context);
}

const _note = 'Lunch';
const _requestedSats = 1000;

/// One character over the 50 a note may hold.
final _rejectedNote = List.filled(51, 'a').join();

class ReceiveOnchainFixture extends StatelessWidget {
  const ReceiveOnchainFixture({super.key, required this.liquid});

  final bool liquid;

  String get _entryId => liquid ? 'receive-liquid' : 'receive-bitcoin';

  // Mainnet shape and length, with intentionally invalid checksums.
  String _sampleAddress({required bool second}) => switch ((liquid, second)) {
    (true, false) => receiveLiquidAddresses.first,
    (true, true) => receiveLiquidAddresses.last,
    (false, false) => receiveBitcoinAddresses.first,
    (false, true) => receiveBitcoinAddresses.last,
  };

  String _payload(
    String address, {
    required bool payjoinEnabled,
    required bool requested,
    required String note,
  }) {
    if (!payjoinEnabled && !requested && note.isEmpty) return address;
    return Uri(
      scheme: liquid ? 'liquidnetwork' : 'bitcoin',
      path: address,
      queryParameters: {
        if (requested) 'amount': '0.00001',
        if (note.isNotEmpty) 'message': note,
        if (liquid) 'assetid': AssetConstants.lbtcMainnet,
        if (payjoinEnabled) 'pj': 'https://payjoin.example.invalid/receive',
      },
    ).toString();
  }

  @override
  Widget build(BuildContext context) {
    final extra = GoRouterState.of(context).extra;
    final wallet = extra is ReceiveEntryWallet
        ? extra
        : liquid
        ? ReceiveEntryWallet.instant
        : ReceiveEntryWallet.bitcoin;
    final variant = AtlasFixtureVariants.of(context, _entryId);
    final second = variant.endsWith('second');
    // A typed amount holds the QR back until it is confirmed, which the app
    // does after a pause; the atlas shows each moment as its own variant.
    final pending = variant.startsWith('pending-amount');
    final requested = variant.startsWith('confirmed-amount');
    // The app puts a valid note in the request, and keeps the previous one
    // while the field holds a note it rejects.
    final noteError = variant.startsWith('note-error');
    final noted = variant.startsWith('note') && !noteError;
    final note = switch (variant) {
      _ when noteError => _rejectedNote,
      _ when noted => _note,
      _ => '',
    };
    String variantOf({required bool second}) {
      final base = switch (variant) {
        _ when pending => 'pending-amount',
        _ when requested => 'confirmed-amount',
        _ when noteError => 'note-error',
        _ when noted => 'note',
        _ => '',
      };
      return base.isEmpty
          ? (second ? 'second' : 'first')
          : (second ? '$base-second' : base);
    }

    final addresses = demoAddresses(wallet.walletId, receive: true);
    final unused = [
      for (final item in addresses)
        if (!item.used) item.value,
    ];
    final address = addresses.isEmpty
        ? _sampleAddress(second: second)
        : (second ? unused.lastOrNull : unused.firstOrNull) ??
              addresses.first.value;
    final allowsPayjoin = !liquid && wallet.allowsPayjoin;
    final payjoin =
        allowsPayjoin && AtlasPayjoinScope.of(context).receiveEnabled;
    final payload = _payload(
      address,
      payjoinEnabled: payjoin,
      requested: requested,
      note: noted ? _note : '',
    );
    void copyAddress() => copyReceiveFixture(context, payload);
    // As the app: a tap on the address opens it with its copy, link,
    // explorer and share actions, like transaction details.
    void openAddress() => ReceiveAddressSheet.show(
      context,
      // Simulated: the atlas never launches an external app.
      builder: (sheetContext) => ReceiveAddressSheet(
        address: address,
        request: payload,
        onShare: () => Navigator.of(sheetContext).pop(),
        onExplorer: () => Navigator.of(sheetContext).pop(),
      ),
    );
    // The page announces it, as in the app. The atlas has two fixed
    // addresses and toggles between them.
    void newAddress() {
      AtlasFixtureVariants.select(
        context,
        _entryId,
        variantOf(second: !second),
      );
    }

    return receiveFixtureScaffold(
      context,
      method: liquid
          ? ReceiveNetworkMethod.liquid
          : ReceiveNetworkMethod.bitcoin,
      entryWallet: wallet,
      backEntryId: 'home-wallet',
      child: ReceiveQrPage(
        isLightning: false,
        qrPayload: pending ? '' : payload,
        addressText: address,
        address: ReceiveAddressText(
          address,
          style: context.bullType.body.copyWith(decorationThickness: 1.5),
          onOpen: openAddress,
          onCopy: copyAddress,
        ),
        onOpenAddress: openAddress,
        onCopyAddress: copyAddress,
        amountInput: ReceiveAmountRequestRow(
          sats: requested ? _requestedSats : null,
          onTap: () => ReceiveAmountRequestSheet.show(
            context,
            child: Builder(
              builder: (sheetContext) => ReceiveAmountRequestSheet(
                amountInput: AtlasAmountPreview(
                  initialSat: requested ? _requestedSats : null,
                  editable: true,
                  builder: (controller) => ReceiveAmountField(
                    controller:
                        controller ??
                        (throw StateError('Missing preview controller')),
                    readOnly: false,
                    isLiquid: liquid,
                    framed: true,
                    defaultCurrencyCode: 'USD',
                    currencies: receiveQuotes,
                    onEntryChanged: _inertEntry,
                    showCurrencyMenu: false,
                  ),
                ),
                onDone: () => Navigator.of(sheetContext).pop(),
              ),
            ),
          ),
        ),
        advancedSettings: ReceiveSettingsSheetFixture(
          inline: true,
          address: address,
          addressIndex: second ? 2 : 1,
          note: note,
          noteError: noteError ? const ReceiveNoteTooLong(maxLength: 50) : null,
          onNewAddress: newAddress,
          showPayjoin: allowsPayjoin,
          onOpenPayjoinSettings: () => AtlasLink.follow(
            context,
            AtlasNavigationAction.openReceivePayjoinSettings,
          ),
        ),
      ),
    );
  }
}
