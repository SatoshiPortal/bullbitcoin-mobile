import 'package:mempool/mempool.dart' show MempoolLinks;
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import '../entities/explorer_page.dart';
import '../scan_anything_failure.dart';

/// A page on the user's configured mempool explorer.
class GetExplorerLinkUsecase {
  final MempoolLinks _links;

  const GetExplorerLinkUsecase({required this._links});

  @useResult
  Future<Result<Uri, ScanAnythingFailure>> execute(ExplorerPage page) async {
    final link = switch (page) {
      ExplorerTransaction(:final txid, :final network) =>
        await _links.transaction(txid, network: network),
      ExplorerAddress(:final address, :final network) => await _links.address(
        address,
        network: network,
      ),
    };
    return switch (link) {
      Ok(:final value) => Ok(value),
      Err(:final failure) => Err(ScanAnythingExplorerFailure('$failure')),
    };
  }
}
