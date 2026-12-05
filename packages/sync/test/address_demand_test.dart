import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/inventory.dart';
import 'package:sync/src/data/wallet_projections.dart';
import 'package:sync/src/public/sync.dart' show walletOver;
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;

import '../../secrets/test/support/open_inventory.dart';
import 'support/projection_fakes.dart';

import 'package:sync/src/data/freeze_authority.dart';

void main() {
  final key = WalletKey(id: 'demand', network: BitcoinNetwork.testnet);
  late ScriptedRevisions revisions;
  late ScriptedSource source;
  late WalletProjections projections;

  setUp(() {
    revisions = ScriptedRevisions(key);
    source = ScriptedSource(revisions);
    projections = WalletProjections(
      freezes: FreezeAuthority(MemoryFreezeStore()),
      revisions: revisions,
      changes: revisions.changes.stream,
      source: source,
    );
  });
  tearDown(() => projections.close());

  test('explicit derivation refuses a grant revoked while deriving', () async {
    final directory = Directory.systemTemp.createTempSync('derive-explicit-');
    final opened = await openFreshInventory(directory);
    final inventory = opened.inventory;
    addTearDown(() async {
      await inventory.close();
      await opened.admission.close();
      directory.deleteSync(recursive: true);
    });
    final catalogue = SecretsWalletCatalog.foreground(inventory);
    final deferred = _DeferredAddresses(source);
    final scoped = WalletProjections(
      freezes: FreezeAuthority(MemoryFreezeStore()),
      revisions: revisions,
      changes: revisions.changes.stream,
      source: deferred,
      catalogueSignal: catalogue.walletCatalogue,
      bindCatalogue: catalogue.bindWalletCatalogue,
    );
    addTearDown(scoped.close);
    addTearDown(deferred.release);
    final wallet = walletOver(scoped, key, 0);
    expect(await wallet.load(), isA<Ok>());
    expect(await wallet.snapshots.first, same(wallet.snapshot));
    expect(deferred.calls, 0);

    final deriving = wallet.addresses.derive(40);
    await deferred.firstEntered.future;
    final views = inventory.openedViews;
    if (views == null) fail('Expected an opened view');
    expect(await views.activate(views.views.single.id), isA<Ok>());
    expect(await wallet.load(), isA<Ok>());
    deferred.first.complete('revoked');
    expect(
      await deriving,
      isA<Err<DerivedAddress, SyncFailure>>().having(
        (result) => result.failure,
        'failure',
        isA<SyncClosedFailure>(),
      ),
    );
    expect(deferred.calls, 1);
  });

  test('an address watched before the first load is served once it is '
      'published, without hydrating per subscriber', () async {
    final wallet = walletOver(projections, key, 0);
    final first = wallet.addresses.at(40).stream;
    final second = wallet.addresses.at(40).stream;
    final firstReady = first.firstWhere(
      (value) => value.status == ValueStatus.ready,
    );
    final secondReady = second.firstWhere(
      (value) => value.status == ValueStatus.ready,
    );
    await Future<void>.delayed(Duration.zero);
    // Subscribing records the demand; it neither loads nor derives.
    expect(source.maps, 0);
    expect(source.derives, 0);

    expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());
    for (final ready in [firstReady, secondReady]) {
      final value = await ready.timeout(const Duration(seconds: 2));
      expect(value.data?.address, 'addr-external-40');
    }
    expect(source.maps, 1);
    expect(source.derives, 1);
  });

  test('a late address result from a revoked grant restarts current demand', () async {
    final directory = Directory.systemTemp.createTempSync('derive-grant-');
    final opened = await openFreshInventory(directory);
    final inventory = opened.inventory;
    addTearDown(() async {
      await inventory.close();
      await opened.admission.close();
      directory.deleteSync(recursive: true);
    });
    final catalogue = SecretsWalletCatalog.foreground(inventory);
    final deferred = _DeferredAddresses(source);
    final scoped = WalletProjections(
      freezes: FreezeAuthority(MemoryFreezeStore()),
      revisions: revisions,
      changes: revisions.changes.stream,
      source: deferred,
      catalogueSignal: catalogue.walletCatalogue,
      bindCatalogue: catalogue.bindWalletCatalogue,
    );
    addTearDown(scoped.close);
    final wallet = walletOver(scoped, key, 0);
    final address = wallet.addresses.at(40);
    final seen = <String>[];
    final ready = Completer<String>();
    final subscription = address.stream.listen((value) {
      if (value.data?.address case final data?) seen.add(data);
      if (value.data?.address == 'current' && !ready.isCompleted) {
        ready.complete('current');
      }
    });
    addTearDown(subscription.cancel);
    addTearDown(deferred.release);

    expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());
    await deferred.firstEntered.future;
    final views = inventory.openedViews;
    if (views == null) fail('Expected an opened view');
    expect(await views.activate(views.views.single.id), isA<Ok>());
    // A new grant publishes the same wallet generation while G0 still derives.
    expect(await wallet.load(), isA<Ok<WalletRevision, SyncFailure>>());
    expect(address.now.status, ValueStatus.notLoaded);
    expect(deferred.calls, 1);

    deferred.first.complete('revoked');
    await deferred.secondEntered.future.timeout(const Duration(seconds: 3));
    expect(address.now.status, ValueStatus.notLoaded);
    deferred.second.complete('current');
    expect(await ready.future.timeout(const Duration(seconds: 3)), 'current');
    expect(seen, ['current']);
    expect(deferred.calls, 2);
  });
}

final class _DeferredAddresses implements SnapshotSource {
  final SnapshotSource delegate;
  final firstEntered = Completer<void>();
  final secondEntered = Completer<void>();
  final first = Completer<String>();
  final second = Completer<String>();
  var calls = 0;

  _DeferredAddresses(this.delegate);

  void release() {
    if (!first.isCompleted) first.complete('revoked');
    if (!second.isCompleted) second.complete('current');
  }

  @override
  Future<Result<LoadedSnapshot, SyncFailure>> load(
    WalletKey key,
    MappedWalletSnapshot? current,
  ) => delegate.load(key, current);

  @override
  Future<Result<DerivedAddress, SyncFailure>> derive(
    WalletKey key,
    Keychain keychain,
    int index,
  ) async {
    final (entered, data) = switch (++calls) {
      1 => (firstEntered, first),
      2 => (secondEntered, second),
      _ => throw StateError('Unexpected address derivation'),
    };
    entered.complete();
    return Ok(
      DerivedAddress(
        keychain: keychain,
        index: index,
        address: await data.future,
      ),
    );
  }
}
