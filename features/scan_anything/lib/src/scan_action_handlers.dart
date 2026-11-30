import 'package:flutter/widgets.dart';
import 'package:primitives/primitives.dart' show Network;
import 'package:wallet_import/wallet_import.dart'
    show WatchOnlyExport, WatchOnlyInput;

/// The screens the scanner's actions open. Each belongs to another feature, so
/// the host supplies them and the scanner depends on none of those features.
final class ScanActionHandlers {
  /// Opens Send with [request] applied as if scanned there.
  final Future<void> Function(
    BuildContext context,
    String request, {
    required bool silentPayment,
  })
  send;

  /// Opens a transfer from the other chain to [address].
  final Future<void> Function(
    BuildContext context,
    String address,
    Network network,
  )
  swapToAddress;

  /// Opens the review of a signed transaction or PSBT before broadcast.
  final Future<void> Function(BuildContext context, String payload)
  reviewAndBroadcast;

  final Future<void> Function(BuildContext context, WatchOnlyInput input)
  importWatchOnly;

  /// Lets the user pick one of [export]'s accounts, then imports it.
  final Future<void> Function(BuildContext context, WatchOnlyExport export)
  importWatchOnlyExport;

  /// Opens the Electrum server settings offering [server] for adding.
  final Future<void> Function(BuildContext context, String server)
  addElectrumServer;

  final Future<void> Function(BuildContext context, String walletId) openWallet;

  const ScanActionHandlers({
    required this.send,
    required this.swapToAddress,
    required this.reviewAndBroadcast,
    required this.importWatchOnly,
    required this.importWatchOnlyExport,
    required this.addElectrumServer,
    required this.openWallet,
  });
}
