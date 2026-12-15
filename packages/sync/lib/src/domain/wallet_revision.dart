import 'package:meta/meta.dart';

import 'wallet_key.dart';

/// Opaque value representing a wallet's lifecycle/incarnation before any
/// revision exists (for example, pre-prepared funding requests).
final class WalletLifecycleToken {
  final WalletKey key;
  final int _generation;

  const WalletLifecycleToken._(this.key, this._generation);

  @override
  String toString() => 'WalletLifecycleToken($key, g$_generation)';

  @override
  bool operator ==(Object other) =>
      other is WalletLifecycleToken &&
      other.key == key &&
      other._generation == _generation;

  @override
  int get hashCode => Object.hash(key, _generation);
}

/// Opaque committed revision token for one wallet key and lifecycle.
final class WalletRevision {
  final WalletKey key;
  final int _generation;
  final int _revision;

  const WalletRevision._(this.key, this._generation, this._revision);

  /// True iff [other] belongs to the same wallet key and lifecycle incarnation.
  bool sameLifecycle(WalletRevision other) =>
      key == other.key && _generation == other._generation;

  /// True iff [other] shares the same lifecycle and this revision is at or
  /// after [other].
  bool isAtOrAfter(WalletRevision other) =>
      sameLifecycle(other) && _revision >= other._revision;

  @override
  String toString() => 'WalletRevision($key, $_generation:$_revision)';

  @override
  bool operator ==(Object other) =>
      other is WalletRevision &&
      other.key == key &&
      other._generation == _generation &&
      other._revision == _revision;

  @override
  int get hashCode => Object.hash(key, _generation, _revision);
}

@internal
WalletLifecycleToken internalWalletRevisionLifecycle(WalletRevision rev) =>
    WalletLifecycleToken._(rev.key, rev._generation);

@internal
String internalWalletRevisionLabel(WalletRevision rev) =>
    '${rev._generation}:${rev._revision}';

@internal
WalletLifecycleToken internalWalletLifecycleToken({
  required WalletKey key,
  required int generation,
}) {
  if (generation < 0) {
    throw ArgumentError.value(
      generation,
      'generation',
      'Lifecycle generation must be non-negative',
    );
  }
  return WalletLifecycleToken._(key, generation);
}

@internal
int internalWalletLifecycleGeneration(WalletLifecycleToken token) =>
    token._generation;

@internal
WalletRevision internalWalletRevision({
  required WalletKey key,
  required int generation,
  required int revision,
}) {
  if (generation < 0 || revision < 0) {
    throw ArgumentError('Generation and revision must be non-negative');
  }
  return WalletRevision._(key, generation, revision);
}

@internal
({int generation, int revision}) internalWalletRevisionNumbers(
  WalletRevision revision,
) => (generation: revision._generation, revision: revision._revision);

enum WalletLifecycle { active, pendingWrite, deleted }

final class WalletRevisionState {
  final WalletRevision stamp;
  final WalletLifecycle lifecycle;
  final int initializedSchema;
  final int? issuedReceiveIndex;
  final bool syncFailed;

  const WalletRevisionState({
    required this.stamp,
    required this.lifecycle,
    this.initializedSchema = 0,
    this.issuedReceiveIndex,
    this.syncFailed = false,
  });
}

/// A committed writer outcome includes the exact durable version to publish.
sealed class WriterOutcome {
  final WalletRevision revision;
  const WriterOutcome(this.revision);
}

final class WriterCommitted extends WriterOutcome {
  const WriterCommitted(super.revision);
}

final class WriterUnchanged extends WriterOutcome {
  const WriterUnchanged(super.revision);
}

final class ReceiveAddressIssued extends WriterOutcome {
  final String address;
  final int index;

  ReceiveAddressIssued(
    super.revision, {
    required this.address,
    required this.index,
  }) {
    if (address.isEmpty || index < 0) {
      throw ArgumentError(
        'A receive address and non-negative index are required',
      );
    }
  }
}
