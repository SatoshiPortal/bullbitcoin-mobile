import 'package:primitives/primitives.dart';
import 'package:wallet_import/wallet_import.dart'
    show WatchOnlyExport, WatchOnlyInput;

import 'existing_wallet.dart';
import 'explorer_page.dart';

/// Something the user can do with scanned content, carrying what it needs.
sealed class ScanAction {
  const ScanAction();
}

/// Pay [request]; a silent payment address goes through the SP wallet.
final class SendAction extends ScanAction {
  final String request;
  final bool silentPayment;

  const SendAction(this.request, {this.silentPayment = false});
}

/// Pay [address] from a wallet on the other chain.
final class SwapToAddressAction extends ScanAction {
  final String address;
  final Network network;

  const SwapToAddressAction(this.address, this.network);
}

final class OpenInExplorerAction extends ScanAction {
  final ExplorerPage page;

  const OpenInExplorerAction(this.page);
}

/// Review a signed transaction or PSBT and broadcast it.
final class ReviewAndBroadcastAction extends ScanAction {
  final String payload;

  const ReviewAndBroadcastAction(this.payload);
}

final class ImportWatchOnlyAction extends ScanAction {
  final WatchOnlyInput input;

  const ImportWatchOnlyAction(this.input);
}

/// Pick one of a signer export's accounts, then import it as watch-only.
final class ImportWatchOnlyExportAction extends ScanAction {
  final WatchOnlyExport export;

  const ImportWatchOnlyExportAction(this.export);
}

final class OpenWalletAction extends ScanAction {
  final ExistingWallet wallet;

  const OpenWalletAction(this.wallet);
}

/// Offer [server], as scanned, in the Electrum server settings.
final class AddElectrumServerAction extends ScanAction {
  final String server;

  const AddElectrumServerAction(this.server);
}

final class CopyAction extends ScanAction {
  final String text;

  const CopyAction(this.text);
}
