import 'package:bull_logger/bull_logger.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:primitives/primitives.dart'
    show Network, NetworkEnv, UnsupportedNetworkException;

import 'satoshifier.dart' hide Network;
import 'satoshifier.dart' as sat show Network;

part 'payment_request.freezed.dart';

@freezed
sealed class PaymentRequest with _$PaymentRequest {
  const factory PaymentRequest.bitcoin({
    required String address,
    required bool isTestnet,
  }) = BitcoinPaymentRequest;

  const factory PaymentRequest.liquid({
    required String address,
    required bool isTestnet,
  }) = LiquidPaymentRequest;

  const factory PaymentRequest.lnAddress({required String address}) =
      LnAddressPaymentRequest;

  const factory PaymentRequest.bolt11({
    required String invoice,
    required int amountSat,
    required String paymentHash,
    @Default('') String description,
    required int expiresAt,
    required bool isTestnet,
  }) = Bolt11PaymentRequest;

  const factory PaymentRequest.bip21({
    required Network network,
    required String uri,
    required String address,
    @Default('') String label,
    @Default('') String message,
    int? amountSat,
    @Default('') String lightning,
    @Default('') String pj,
    @Default('') String pjos,
  }) = Bip21PaymentRequest;

  const factory PaymentRequest.psbt({required String psbt}) =
      PsbtPaymentRequest;

  const PaymentRequest._();

  int? get amountSat => switch (this) {
    BitcoinPaymentRequest() => null,
    LiquidPaymentRequest() => null,
    LnAddressPaymentRequest() => null,
    Bolt11PaymentRequest(amountSat: final amountSat) => amountSat,
    Bip21PaymentRequest(amountSat: final amountSat) => amountSat,
    PsbtPaymentRequest() => null,
  };

  /// Reads [data] with [Satoshifier] and keeps what this type can express.
  static Future<PaymentRequest> parse(String data) async {
    final parsed = await Satoshifier.tryParse(data);
    final request = _from(parsed is Bip21 ? await _payable(parsed) : parsed);
    if (request != null) return request;
    const failure = 'Invalid payment request';
    log.warning(failure);
    throw failure;
  }

  /// A link without an address is paid by its Lightning part, unless the two
  /// ask for different amounts. [link] itself when it has an address.
  static Future<Satoshifier?> _payable(Bip21 link) async {
    if (link.address != null) return link;
    final lightning = await Satoshifier.tryParse(link.lightning);
    return switch (lightning) {
      Bolt11(:final sats) when link.sats != 0 && link.sats != sats => null,
      _ => lightning,
    };
  }

  /// Null for keys and descriptors, and for the networks [isTestnet] cannot
  /// name: the caller validates a regtest address against its environment.
  static PaymentRequest? _from(Satoshifier? parsed) {
    switch (parsed) {
      case BitcoinAddress(network: sat.Network.bitcoinRegtest) ||
          LiquidAddress(network: sat.Network.liquidRegtest) ||
          Bip21(
            network: sat.Network.bitcoinRegtest || sat.Network.liquidRegtest,
          ):
        return null;
      case BitcoinAddress(:final address, :final network):
        return PaymentRequest.bitcoin(
          address: address,
          isTestnet: network.isTestnet,
        );
      case LiquidAddress(:final address, :final network):
        return PaymentRequest.liquid(
          address: address,
          isTestnet: network.isTestnet,
        );
      case Lnurl(:final address):
        return PaymentRequest.lnAddress(address: address);
      case final Bolt11 bolt11:
        return PaymentRequest.bolt11(
          invoice: bolt11.invoice,
          amountSat: bolt11.sats,
          paymentHash: bolt11.paymentHash,
          description: bolt11.description,
          expiresAt: bolt11.expiresAt,
          isTestnet: bolt11.isTestnet,
        );
      case Bip21(:final address?, :final network?) && final bip21:
        return PaymentRequest.bip21(
          network: network.toPrimitives,
          uri: bip21.uri,
          address: address,
          label: bip21.label,
          message: bip21.message,
          // Satoshifier reports a link without an amount as zero.
          amountSat: bip21.sats == 0 ? null : bip21.sats,
          lightning: bip21.lightning,
          pj: bip21.pj,
          pjos: bip21.pjos,
        );
      case Psbt(:final psbt):
        return PaymentRequest.psbt(psbt: psbt);
      // Send recognises an Ark address itself.
      case ArkAddress() ||
          Bip21() ||
          LightningInvoice() ||
          WatchOnly() ||
          WatchOnlyXpub() ||
          WatchOnlyDescriptor() ||
          null:
        return null;
    }
  }

  bool get isBolt11 => this is Bolt11PaymentRequest;
  bool get isLnAddress => this is LnAddressPaymentRequest;
  bool get isBip21 => this is Bip21PaymentRequest;
  bool get isBitcoinAddress => this is BitcoinPaymentRequest;
  bool get isLiquidAddress => this is LiquidPaymentRequest;
  bool get isPsbt => this is PsbtPaymentRequest;

  bool get isTestnet => switch (this) {
    BitcoinPaymentRequest(isTestnet: final isTestnet) => isTestnet,
    LiquidPaymentRequest(isTestnet: final isTestnet) => isTestnet,
    Bolt11PaymentRequest(isTestnet: final isTestnet) => isTestnet,
    Bip21PaymentRequest(network: final network) => switch (network.env) {
      NetworkEnv.mainnet => false,
      NetworkEnv.testnet => true,
      _ => throw const UnsupportedNetworkException(),
    },
    LnAddressPaymentRequest() => false,
    PsbtPaymentRequest() => false,
  };

  String get name => switch (this) {
    BitcoinPaymentRequest() => 'Bitcoin Onchain',
    LiquidPaymentRequest() => 'Liquid Onchain',
    LnAddressPaymentRequest() => 'Lightning Address',
    Bolt11PaymentRequest() => 'Bolt11',
    Bip21PaymentRequest() => 'BIP21',
    PsbtPaymentRequest() => 'PSBT',
  };
}
