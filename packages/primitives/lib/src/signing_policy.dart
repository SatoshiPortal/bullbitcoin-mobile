import 'network.dart';

/// Asked before the app signs for an ordinary wallet.
abstract interface class SigningPolicy {
  /// [outputAddresses]: the addresses of every output of the transaction to
  /// sign, in order; empty when the caller does not pass them. A policy may
  /// refuse an empty list.
  Future<bool> allows({
    required String walletId,
    required Network network,
    required List<String> outputAddresses,
  });
}

/// Default [SigningPolicy] that allows every signing request.
final class UnrestrictedSigningPolicy implements SigningPolicy {
  const UnrestrictedSigningPolicy();

  @override
  Future<bool> allows({
    required String walletId,
    required Network network,
    required List<String> outputAddresses,
  }) async => true;
}
