import 'dart:math';

import 'package:bull_logger/bull_logger.dart';
import 'package:labels/labels.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/sync.dart';

import '../domain/address_view_failure.dart';
import '../domain/wallet_address.dart';
import '../domain/wallet_address_repository.dart';

final class SyncAddressRepository implements WalletAddressRepository {
  final Labels _labels;
  final Future<Result<Wallet, SyncFailure>> Function(WalletKey) _loadWallet;
  final Future<Result<({String address, int index}), SyncFailure>> Function(
    WalletKey, {
    bool advance,
  })
  _receive;
  final Future<Result<int?, SyncFailure>> Function(WalletKey) _issuedIndex;

  const SyncAddressRepository({
    required this._labels,
    required this._loadWallet,
    required this._receive,
    required this._issuedIndex,
  });

  @override
  Future<Result<WalletAddress, AddressViewFailure>> at(
    WalletKey key,
    int index,
  ) async {
    if (index < 0) return Err(_unavailable(const SyncNotFoundFailure()));
    switch (await _loadWallet(key)) {
      case Err(:final failure):
        return Err(_unavailable(failure));
      case Ok(value: final wallet):
        if (wallet.key != key) {
          return Err(_unavailable(const SyncInvalidCatalogFailure()));
        }
        final snapshot = wallet.snapshot;
        if (snapshot == null) return Err(_unavailable(const SyncBusyFailure()));
        return switch (await _derive(
          wallet,
          snapshot.addresses,
          index,
          Keychain.external,
        )) {
          Ok(:final value) => _stillPublished(
            wallet,
            snapshot,
            await attachLabels(value),
          ),
          Err(:final failure) => Err(failure),
        };
    }
  }

  @override
  Future<Result<WalletAddress, AddressViewFailure>> receive(
    WalletKey key, {
    required bool advance,
  }) async {
    // A reconciled busy write can advance the durable high-water mark.
    // Retry native admission only, never validation or labels after issuance.
    for (var attempt = 0; ; attempt++) {
      switch (await _receive(key, advance: advance)) {
        case Ok(value: final issued):
          if (attempt > 0) {
            log.fine('Receive writer recovered retries=$attempt');
          }
          if (await validateAddress(issued.address, key.network) case Err()) {
            return const Err(AddressViewInvalidAddressFailure());
          }
          try {
            return Ok(
              await attachLabels(_address(key, issued.index, issued.address)),
            );
          } on Exception catch (error) {
            return Err(
              AddressViewAddressesUnavailableFailure(
                error.runtimeType.toString(),
              ),
            );
          }
        case Err(failure: SyncBusyFailure()):
          if (attempt == 4) {
            log.warning('Receive address failed reason=busy attempts=5');
            return const Err(AddressViewWriterBusyFailure());
          }
          if (attempt == 0) {
            log.warning('Receive writer busy retry scheduled');
          }
          await Future<void>.delayed(
            Duration(milliseconds: 250 * (attempt + 1)),
          );
        case Err(:final failure):
          return Err(_unavailable(failure));
      }
    }
  }

  @override
  Future<Result<List<WalletAddress>, AddressViewFailure>> list(
    WalletKey key, {
    required bool change,
    int? limit,
    int? fromIndex,
  }) async {
    int? issued;
    if (change) {
      // Liquid does not expose change history.
      if (key.network is! BitcoinNetwork) return const Ok([]);
    } else {
      switch (await _issuedIndex(key)) {
        case Ok(:final value):
          issued = value;
        case Err(:final failure):
          return Err(_unavailable(failure));
      }
    }
    if (fromIndex != null && fromIndex < 0) return const Ok([]);

    final Wallet wallet;
    switch (await _loadWallet(key)) {
      case Ok(:final value):
        wallet = value;
      case Err(:final failure):
        return Err(_unavailable(failure));
    }
    if (wallet.key != key) {
      return Err(_unavailable(const SyncInvalidCatalogFailure()));
    }
    final snapshot = wallet.snapshot;
    if (snapshot == null) return Err(_unavailable(const SyncBusyFailure()));
    final book = snapshot.addresses;

    final int from;
    if (fromIndex != null) {
      from = fromIndex;
    } else {
      final index = change
          ? book.changeIndex
          : max(issued ?? -1, book.receiveIndex);
      if (index == null) {
        return Err(_unavailable(const SyncUnsupportedNetworkFailure()));
      }
      from = index;
    }
    if (from < 0) return const Ok([]);
    final to = limit == null ? 0 : max(from - limit + 1, 0);
    final step = from <= to ? 1 : -1;
    final keychain = change ? Keychain.internal : Keychain.external;
    final projected = await Future.wait([
      for (var offset = 0; offset <= (to - from).abs(); offset++)
        _derive(wallet, book, from + offset * step, keychain),
    ]);

    final addresses = <WalletAddress>[];
    for (final result in projected) {
      switch (result) {
        case Ok(:final value):
          addresses.add(value);
        case Err(:final failure):
          return Err(failure);
      }
    }
    switch (addressUsage(
      transactions: snapshot.history,
      utxos: snapshot.utxos,
    )) {
      case Ok(:final value):
        final enriched = <WalletAddress>[];
        for (final address in addresses) {
          final usage = value[address.address];
          enriched.add(
            await attachLabels(
              address.copyWith(
                balanceSat: usage?.balanceSat.toInt() ?? 0,
                nrOfTransactions: usage?.transactionCount ?? 0,
                updatedAt: DateTime.now(),
              ),
            ),
          );
        }
        return _stillPublished(wallet, snapshot, enriched);
      case Err(:final failure):
        return Err(_unavailable(failure));
    }
  }

  @override
  Future<WalletAddress> attachLabels(WalletAddress address) async {
    final labels = (await _labels.fetch(reference: address.address))
        .fold((labels) => labels, (_) => const <Label>[]);
    return address.copyWith(labels: labels);
  }

  Future<Result<WalletAddress, AddressViewFailure>> _derive(
    Wallet wallet,
    AddressBook book,
    int index,
    Keychain keychain,
  ) async {
    final known = book.at(index, keychain);
    if (known != null) return Ok(_address(wallet.key, index, known.address));
    return switch (await wallet.addresses.derive(index, keychain: keychain)) {
      Ok(:final value) => Ok(_address(wallet.key, index, value.address)),
      Err(:final failure) => Err(_unavailable(failure)),
    };
  }

  Result<T, AddressViewFailure> _stillPublished<T>(
    Wallet wallet,
    WalletSnapshot captured,
    T value,
  ) {
    final current = wallet.snapshot;
    if (current == null || !identical(current.addresses, captured.addresses)) {
      return Err(_unavailable(const SyncBusyFailure()));
    }
    return Ok(value);
  }

  WalletAddress _address(WalletKey key, int index, String address) {
    final now = DateTime.now();
    return WalletAddress(
      walletId: key.id,
      index: index,
      address: address,
      createdAt: now,
      updatedAt: now,
    );
  }

  static AddressViewAddressesUnavailableFailure _unavailable(
    SyncFailure failure,
  ) => AddressViewAddressesUnavailableFailure(failure.logCode);
}
