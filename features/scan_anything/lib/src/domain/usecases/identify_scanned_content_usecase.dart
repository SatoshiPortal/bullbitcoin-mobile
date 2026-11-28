import 'package:address_view/payment_destination.dart' show PaymentDestinations;
import 'package:bull_logger/bull_logger.dart';
import 'package:convert/convert.dart';
import 'package:electrum/electrum.dart' show ElectrumUrlParser;
import 'package:meta/meta.dart';
import 'package:preferences/preferences.dart' show ActiveEnvironmentReader;
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:secrets/secrets.dart' show WalletInventory;
import 'package:silent/silent.dart'
    show Silent, SilentAddress, SilentAddressKind;
import 'package:sync/sync.dart' show BitcoinTx;
import 'package:wallet_import/wallet_import.dart'
    show WatchOnlyExport, WatchOnlyInput;

import '../entities/existing_wallet.dart';
import '../entities/scanned_content.dart';
import '../scan_anything_failure.dart';
import '../scanned_formats.dart';

typedef RawTransactionCheck = Future<bool> Function(String hex);
typedef PaymentRequestParser = Future<PaymentRequest> Function(
  String text,
  NetworkEnv active,
);

/// Whether some wallet can fund a swap to an external address on a network.
typedef CanSwapTo = Future<bool> Function(Network destination);

Future<bool> _decodesAsTransaction(String text) async {
  try {
    await BitcoinTx.fromBytes(hex.decode(text));
    return true;
  } on Exception {
    return false;
  }
}

Future<PaymentRequest> _detectPayment(String text, NetworkEnv active) =>
    const PaymentDestinations().detectOnAnyNetwork(text, active: active);

/// Works out what a scanned or pasted text is: each format is read by the
/// package that owns it, then checked against the app's network and enriched
/// with what the user's wallets allow.
class IdentifyScannedContentUsecase {
  final ActiveEnvironmentReader _environment;
  final WalletInventory _inventory;
  final Silent _silent;
  final CanSwapTo _canSwapTo;
  final RawTransactionCheck _isRawTransaction;
  final PaymentRequestParser _parsePayment;
  final DateTime Function() _now;

  IdentifyScannedContentUsecase({
    required this._environment,
    required this._inventory,
    required this._silent,
    required this._canSwapTo,
    this._isRawTransaction = _decodesAsTransaction,
    this._parsePayment = _detectPayment,
    this._now = DateTime.now,
  });

  @useResult
  Future<Result<ScannedContent, ScanAnythingFailure>> execute(
    String input,
  ) async {
    final text = input.trim();
    if (text.isEmpty) return const Err(ScanAnythingEmptyInputFailure());

    // Secrets first, so no later parser sees or logs them.
    if (ScannedFormats.isRecoveryPhrase(text)) {
      return const Ok(RecoveryPhraseContent());
    }
    if (ScannedFormats.isPrivateKey(text)) {
      return const Ok(PrivateKeyContent());
    }

    final NetworkEnv active;
    switch (await _environment.readActiveEnvironment()) {
      case Ok(:final value):
        active = value.networkEnv;
      case Err(:final failure):
        log.warning('Scan anything: environment unreadable ($failure)');
        return Err(ScanAnythingUnexpectedFailure('$failure'));
    }

    if (ScannedFormats.isTransactionId(text)) {
      return Ok(
        TransactionIdContent(
          txid: text.toLowerCase(),
          network: _bitcoinNetwork(active),
        ),
      );
    }
    if (ScannedFormats.isRawTransactionCandidate(text) &&
        await _isRawTransaction(text)) {
      return Ok(SignedTransactionContent(hex: text.toLowerCase()));
    }
    if (WatchOnlyExport.tryParse(text) case final export?) {
      return Ok(WalletExportContent(export: export));
    }
    if (ScannedFormats.hasExtendedPublicKey(text)) {
      if (await _watchOnly(text, active) case final content?) {
        return Ok(content);
      }
    }
    if (SilentAddress.kindOf(text).isSilentPayment) {
      return switch (await _silentPayment(text, active)) {
        final content? => Ok(content),
        null => const Err(ScanAnythingUnrecognizedFailure()),
      };
    }
    if (ElectrumUrlParser.tryParse(text) case (
      :final cleanUrl,
      :final enableSsl,
      sslExplicit: _,
    )) {
      return Ok(
        ElectrumServerContent(text: text, address: cleanUrl, useSsl: enableSsl),
      );
    }

    final PaymentRequest request;
    try {
      request = await _parsePayment(text, active);
    } on Object catch (error) {
      if (error is Error) rethrow;
      return const Err(ScanAnythingUnrecognizedFailure());
    }
    final content = ScannedContent.fromPaymentRequest(
      request,
      now: _now(),
    ).forEnvironment(active);
    return Ok(switch (content) {
      final BitcoinAddressContent address => address.withSwap(
        canSwap: await _canSwapTo(address.network),
      ),
      final LiquidAddressContent address => address.withSwap(
        canSwap: await _canSwapTo(address.network),
      ),
      _ => content,
    });
  }

  Future<ScannedContent?> _watchOnly(String text, NetworkEnv active) async {
    final WatchOnlyInput input;
    switch (await WatchOnlyInput.parse(text)) {
      case Ok(:final value):
        input = value;
      case Err():
        return null;
    }
    final content = WatchOnlyContent(
      text: text,
      input: input,
    ).forEnvironment(active);
    if (content is! WatchOnlyContent) return content;
    switch (await _inventory.findWalletByPublicKey(
      text,
      network: _bitcoinNetwork(active),
    )) {
      case Ok(value: final wallet?):
        return content.withExistingWallet(
          ExistingWallet(id: wallet.id, label: wallet.label),
        );
      case Ok():
        return content;
      case Err(:final failure):
        log.warning('Scan anything: wallets unreadable ($failure)');
        return content;
    }
  }

  Future<ScannedContent?> _silentPayment(String text, NetworkEnv active) async {
    final BitcoinNetwork network;
    switch (await _silent.recognizeAddress(text)) {
      case Ok(value: SilentAddressKind.silentPaymentMainnet):
        network = BitcoinNetwork.mainnet;
      case Ok(value: SilentAddressKind.silentPaymentTestnet):
        network = BitcoinNetwork.testnet;
      case Ok(value: SilentAddressKind.silentPaymentRegtest):
        network = BitcoinNetwork.regtest;
      case Ok() || Err():
        return null;
    }
    final content = SilentPaymentAddressContent(
      address: text.toLowerCase(),
      network: network,
    ).forEnvironment(active);
    if (content is! SilentPaymentAddressContent) return content;
    return content.withSend(canSend: await _canSendSilentPayment(content));
  }

  Future<bool> _canSendSilentPayment(
    SilentPaymentAddressContent content,
  ) async {
    final (enabled, setUp, wallet) = await (
      _silent.isFeatureEnabled(),
      _silent.isSetUp(),
      _silent.network(),
    ).wait;
    return switch ((enabled, setUp, wallet)) {
      (Ok(value: true), Ok(value: true), Ok(:final value)) =>
        value == content.network,
      _ => false,
    };
  }

  static BitcoinNetwork _bitcoinNetwork(NetworkEnv env) => switch (env) {
    NetworkEnv.mainnet => BitcoinNetwork.mainnet,
    NetworkEnv.testnet => BitcoinNetwork.testnet,
    NetworkEnv.signet => BitcoinNetwork.signet,
    NetworkEnv.regtest => BitcoinNetwork.regtest,
  };
}
