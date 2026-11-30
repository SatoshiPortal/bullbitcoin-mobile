import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:wallet_import/wallet_import.dart'
    show WatchOnlyExport, WatchOnlyInput;

import 'existing_wallet.dart';
import 'explorer_page.dart';
import 'scan_action.dart';

/// What a scanned or pasted text was identified as.
sealed class ScannedContent {
  const ScannedContent();

  /// The payment request [request] describes; a BIP21 URI carrying nothing
  /// beyond its address is that address.
  factory ScannedContent.fromPaymentRequest(
    PaymentRequest request, {
    required DateTime now,
  }) => switch (request) {
    BitcoinPaymentRequest(:final address, :final isTestnet) =>
      BitcoinAddressContent(
        address: address,
        network: isTestnet ? BitcoinNetwork.testnet : BitcoinNetwork.mainnet,
      ),
    LiquidPaymentRequest(:final address, :final isTestnet) =>
      LiquidAddressContent(
        address: address,
        network: isTestnet ? LiquidNetwork.testnet : LiquidNetwork.mainnet,
      ),
    LnAddressPaymentRequest(:final address) => LightningAddressContent(
      address: address,
    ),
    Bolt11PaymentRequest(
      :final invoice,
      :final amountSat,
      :final description,
      :final expiresAt,
      :final isTestnet,
    ) =>
      LightningInvoiceContent(
        invoice: invoice,
        amountSat: amountSat,
        description: description,
        expiresAt: expiresAt > 0
            ? DateTime.fromMillisecondsSinceEpoch(expiresAt * 1000)
            : null,
        isExpired:
            expiresAt > 0 && expiresAt <= now.millisecondsSinceEpoch ~/ 1000,
        isTestnet: isTestnet,
      ),
    Bip21PaymentRequest(
      :final address,
      :final network,
      :final amountSat,
      :final label,
      :final message,
      :final lightning,
      :final pj,
    )
        when amountSat == null &&
            label.isEmpty &&
            message.isEmpty &&
            lightning.isEmpty &&
            pj.isEmpty =>
      switch (network) {
        final BitcoinNetwork network => BitcoinAddressContent(
          address: address,
          network: network,
        ),
        final LiquidNetwork network => LiquidAddressContent(
          address: address,
          network: network,
        ),
      },
    Bip21PaymentRequest(
      :final uri,
      :final address,
      :final network,
      :final amountSat,
      :final label,
      :final lightning,
      :final pj,
    ) =>
      Bip21Content(
        uri: uri,
        address: address,
        network: network,
        amountSat: amountSat,
        label: label,
        hasLightning: lightning.isNotEmpty,
        hasPayjoin: pj.isNotEmpty,
      ),
    PsbtPaymentRequest(:final psbt) => PsbtContent(psbt: psbt),
  };

  /// The scanned text as shown to the user, if it may be shown.
  String? get text;

  /// The network this content names, if any.
  NetworkEnv? get networkEnv => null;

  List<ScanAction> get actions;

  /// This content as used while the app is on [active], or the wrong-network
  /// notice when it belongs to another network.
  ScannedContent forEnvironment(NetworkEnv active) {
    final env = networkEnv;
    if (env == null || env == active) return this;
    // Test keys and test invoices serve every test network.
    final sharedTestFormat =
        _servesAllTestNetworks &&
        env != NetworkEnv.mainnet &&
        active != NetworkEnv.mainnet;
    return sharedTestFormat
        ? this
        : WrongNetworkContent(detected: this, active: active);
  }

  bool get _servesAllTestNetworks => false;
}

final class BitcoinAddressContent extends ScannedContent {
  final String address;
  final BitcoinNetwork network;

  /// Whether a wallet on the Liquid side can fund a swap to this address.
  final bool canSwap;

  const BitcoinAddressContent({
    required this.address,
    required this.network,
    this.canSwap = false,
  });

  BitcoinAddressContent withSwap({required bool canSwap}) =>
      BitcoinAddressContent(
        address: address,
        network: network,
        canSwap: canSwap,
      );

  @override
  String get text => address;

  @override
  NetworkEnv get networkEnv => network.env;

  @override
  List<ScanAction> get actions => [
    SendAction(address),
    OpenInExplorerAction(ExplorerAddress(address, network)),
    if (canSwap) SwapToAddressAction(address, network),
    CopyAction(address),
  ];
}

final class LiquidAddressContent extends ScannedContent {
  final String address;
  final LiquidNetwork network;

  /// Whether a wallet on the Bitcoin side can fund a swap to this address.
  final bool canSwap;

  const LiquidAddressContent({
    required this.address,
    required this.network,
    this.canSwap = false,
  });

  LiquidAddressContent withSwap({required bool canSwap}) =>
      LiquidAddressContent(
        address: address,
        network: network,
        canSwap: canSwap,
      );

  @override
  String get text => address;

  @override
  NetworkEnv get networkEnv => network.env;

  @override
  List<ScanAction> get actions => [
    SendAction(address),
    if (canSwap) SwapToAddressAction(address, network),
    CopyAction(address),
  ];
}

/// A payment URI that carries more than its address.
final class Bip21Content extends ScannedContent {
  final String uri;
  final String address;
  final Network network;
  final int? amountSat;
  final String label;
  final bool hasLightning;
  final bool hasPayjoin;

  const Bip21Content({
    required this.uri,
    required this.address,
    required this.network,
    this.amountSat,
    this.label = '',
    this.hasLightning = false,
    this.hasPayjoin = false,
  });

  @override
  String get text => uri;

  @override
  NetworkEnv get networkEnv => network.env;

  @override
  List<ScanAction> get actions => [
    SendAction(uri),
    if (network case final BitcoinNetwork network)
      OpenInExplorerAction(ExplorerAddress(address, network)),
    CopyAction(uri),
  ];
}

final class LightningInvoiceContent extends ScannedContent {
  final String invoice;
  final int amountSat;
  final String description;
  final DateTime? expiresAt;
  final bool isExpired;
  final bool isTestnet;

  const LightningInvoiceContent({
    required this.invoice,
    required this.amountSat,
    this.description = '',
    this.expiresAt,
    this.isExpired = false,
    this.isTestnet = false,
  });

  @override
  String get text => invoice;

  @override
  NetworkEnv get networkEnv =>
      isTestnet ? NetworkEnv.testnet : NetworkEnv.mainnet;

  @override
  List<ScanAction> get actions => [
    if (!isExpired) SendAction(invoice),
    CopyAction(invoice),
  ];

  @override
  bool get _servesAllTestNetworks => true;
}

/// A Lightning address or LNURL.
final class LightningAddressContent extends ScannedContent {
  final String address;

  const LightningAddressContent({required this.address});

  @override
  String get text => address;

  @override
  List<ScanAction> get actions => [SendAction(address), CopyAction(address)];
}

final class SilentPaymentAddressContent extends ScannedContent {
  final String address;
  final BitcoinNetwork network;

  /// Whether the silent payments wallet can pay this address.
  final bool canSend;

  const SilentPaymentAddressContent({
    required this.address,
    required this.network,
    this.canSend = false,
  });

  SilentPaymentAddressContent withSend({required bool canSend}) =>
      SilentPaymentAddressContent(
        address: address,
        network: network,
        canSend: canSend,
      );

  @override
  String get text => address;

  @override
  NetworkEnv get networkEnv => network.env;

  @override
  List<ScanAction> get actions => [
    if (canSend) SendAction(address, silentPayment: true),
    CopyAction(address),
  ];
}

/// An extended public key or a descriptor.
final class WatchOnlyContent extends ScannedContent {
  @override
  final String text;
  final WatchOnlyInput input;
  final ExistingWallet? existingWallet;

  const WatchOnlyContent({
    required this.text,
    required this.input,
    this.existingWallet,
  });

  WatchOnlyContent withExistingWallet(ExistingWallet? wallet) =>
      WatchOnlyContent(text: text, input: input, existingWallet: wallet);

  @override
  NetworkEnv get networkEnv => input.keyNetwork.env;

  @override
  List<ScanAction> get actions => [
    switch (existingWallet) {
      final wallet? => OpenWalletAction(wallet),
      null => ImportWatchOnlyAction(input),
    },
    CopyAction(text),
  ];

  @override
  bool get _servesAllTestNetworks => true;
}

/// A signer's export offering several script types to choose from.
final class WalletExportContent extends ScannedContent {
  final WatchOnlyExport export;

  const WalletExportContent({required this.export});

  @override
  String? get text => null;

  @override
  List<ScanAction> get actions => [ImportWatchOnlyExportAction(export)];
}

final class PsbtContent extends ScannedContent {
  final String psbt;

  const PsbtContent({required this.psbt});

  @override
  String get text => psbt;

  @override
  List<ScanAction> get actions => [
    ReviewAndBroadcastAction(psbt),
    CopyAction(psbt),
  ];
}

final class SignedTransactionContent extends ScannedContent {
  final String hex;

  const SignedTransactionContent({required this.hex});

  @override
  String get text => hex;

  @override
  List<ScanAction> get actions => [
    ReviewAndBroadcastAction(hex),
    CopyAction(hex),
  ];
}

/// A txid, looked up on the network the app is on.
final class TransactionIdContent extends ScannedContent {
  final String txid;
  final BitcoinNetwork network;

  const TransactionIdContent({required this.txid, required this.network});

  @override
  String get text => txid;

  @override
  List<ScanAction> get actions => [
    OpenInExplorerAction(ExplorerTransaction(txid, network)),
    CopyAction(txid),
  ];
}

final class ElectrumServerContent extends ScannedContent {
  /// The server as scanned, which the server settings read as is.
  @override
  final String text;

  /// `host:port`.
  final String address;
  final bool useSsl;

  const ElectrumServerContent({
    required this.text,
    required this.address,
    required this.useSsl,
  });

  @override
  List<ScanAction> get actions => [
    AddElectrumServerAction(text),
    CopyAction(text),
  ];
}

/// Content for another network than the app's; it offers no actions.
final class WrongNetworkContent extends ScannedContent {
  final ScannedContent detected;
  final NetworkEnv active;

  const WrongNetworkContent({required this.detected, required this.active});

  @override
  String? get text => detected.text;

  @override
  NetworkEnv? get networkEnv => detected.networkEnv;

  @override
  List<ScanAction> get actions => const [];

  @override
  ScannedContent forEnvironment(NetworkEnv active) => this;
}

/// Recovery words, never kept: only the fact that they were scanned.
final class RecoveryPhraseContent extends ScannedContent {
  const RecoveryPhraseContent();

  @override
  String? get text => null;

  @override
  List<ScanAction> get actions => const [];
}

/// A private key, never kept: only the fact that it was scanned.
final class PrivateKeyContent extends ScannedContent {
  const PrivateKeyContent();

  @override
  String? get text => null;

  @override
  List<ScanAction> get actions => const [];
}
