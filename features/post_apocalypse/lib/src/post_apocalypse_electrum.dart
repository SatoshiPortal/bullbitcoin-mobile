import 'package:hashcover/hashcover.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'domain/post_apocalypse_failure.dart';

/// Runs an Electrum operation through the application's server and privacy policy.
abstract interface class PostApocalypseElectrum {
  @useResult
  Future<Result<T, PostApocalypseFailure>> run<T>({
    required BitcoinNetwork network,
    required Future<T> Function(ElectrumConnection connection) operation,
  });
}
