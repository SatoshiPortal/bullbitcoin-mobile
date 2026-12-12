part of 'sync.dart';

final class _Cell<T> implements Observed<T> {
  T _value;
  final _changes = StreamController<T>.broadcast(sync: true);

  _Cell(this._value);

  void set(T value) {
    if (value == _value) return;
    _value = value;
    if (_changes.isClosed) return;
    _changes.add(value);
  }

  void close() => unawaited(_changes.close());

  @override
  T get now => _value;

  @override
  Stream<T> get stream {
    late final StreamController<T> controller;
    StreamSubscription<T>? subscription;
    controller = StreamController<T>(
      onListen: () {
        controller.add(_value);
        if (_changes.isClosed) {
          unawaited(controller.close());
          return;
        }
        subscription = _changes.stream.listen(
          controller.add,
          onDone: controller.close,
        );
      },
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }
}

/// Test wallets hold no native store: every spend command is refused.
final class _NoSpender implements WalletSpender {
  const _NoSpender();

  static Future<Result<T, SyncFailure>> _refused<T>() async =>
      const Err(SyncUnsupportedNetworkFailure());

  @override
  Future<Result<UnsignedSpend, SyncFailure>> build(
    WalletKey key,
    WalletRevision revision,
    SpendRequest request,
  ) => _refused();

  @override
  Future<Result<UnsignedSpend, SyncFailure>> prepareFunding(
    WalletKey key,
    WalletRevision revision,
    BitcoinSpendRequest request, {
    required String context,
  }) => _refused();

  @override
  Future<Result<UnsignedSpend, SyncFailure>> bump(
    WalletKey key,
    WalletRevision revision,
    BumpFeeRequest request,
  ) => _refused();

  @override
  Future<Result<List<UnsignedSpend>, SyncFailure>> consolidate(
    WalletKey key,
    WalletRevision revision,
    ConsolidationRequest request,
  ) => _refused();

  @override
  Future<Result<SpendReceipt, SyncFailure>> broadcast(SignedSpend spend) =>
      _refused();

  @override
  Future<Result<void, SyncFailure>> check(
    WalletKey key,
    WalletRevision revision,
  ) => _refused();

  @override
  Future<Result<SignatureCheck, SyncFailure>> originalSignatures(
    WalletKey key,
    WalletRevision revision,
    String txid,
  ) => _refused();

  @override
  Future<Result<String, SyncFailure>> annotate(
    WalletKey key,
    WalletRevision revision,
    String psbt,
  ) => _refused();

  @override
  Future<Result<BigInt, SyncFailure>> liquidAmountToAddress(
    WalletKey key,
    WalletRevision revision,
    String pset,
    String address,
  ) => _refused();

  @override
  Future<Result<LiquidPsetEffect, SyncFailure>> liquidEffect(
    WalletKey key,
    WalletRevision revision,
    String pset,
  ) => _refused();
}
