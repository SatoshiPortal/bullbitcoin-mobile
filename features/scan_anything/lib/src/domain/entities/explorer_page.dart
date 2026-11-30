import 'package:primitives/primitives.dart';

/// A page on the user's mempool explorer.
sealed class ExplorerPage {
  final BitcoinNetwork network;

  const ExplorerPage(this.network);
}

final class ExplorerTransaction extends ExplorerPage {
  final String txid;

  const ExplorerTransaction(this.txid, super.network);
}

final class ExplorerAddress extends ExplorerPage {
  final String address;

  const ExplorerAddress(this.address, super.network);
}
