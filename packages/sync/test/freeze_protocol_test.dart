import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:sync/setup.dart';
import 'package:sync/src/writer/freeze_authority.dart';
import 'package:sync/sync.dart';
import 'package:sync/testing.dart' show MemoryFreezeStore;

/// Records the order of the protocol's steps.
final class _Steps implements FreezeStorePort, FreezeLeases, HeldFreezeStores {
  final events = <String>[];
  final MemoryFreezeStore labels = MemoryFreezeStore();
  SyncFailure? lockFailure;
  SyncFailure? unlockFailure;
  SyncFailure? leaseFailure;
  Set<String>? origins;
  bool? exhaustive;

  @override
  Future<Result<List<FrozenOutpoint>, SyncFailure>> readAll() =>
      labels.readAll();

  @override
  Future<Result<void, SyncFailure>> freeze(List<FrozenOutpoint> rows) {
    events.add('label:freeze');
    return labels.freeze(rows);
  }

  @override
  Future<Result<void, SyncFailure>> unfreeze(List<Outpoint> outpoints) {
    events.add('label:unfreeze');
    return labels.unfreeze(outpoints);
  }

  @override
  Future<Result<T, SyncFailure>> hold<T>({
    required Set<String> origins,
    required bool exhaustive,
    required Future<Result<T, SyncFailure>> Function(HeldFreezeStores held)
    body,
  }) async {
    this.origins = origins;
    this.exhaustive = exhaustive;
    if (leaseFailure case final failure?) return Err(failure);
    events.add('leases:acquired');
    try {
      return await body(this);
    } finally {
      events.add('leases:released');
    }
  }

  @override
  Future<Result<void, SyncFailure>> lock(Set<Outpoint> outpoints) async {
    events.add('native:lock');
    return lockFailure == null ? const Ok(null) : Err(lockFailure!);
  }

  @override
  Future<Result<void, SyncFailure>> unlock(Set<Outpoint> outpoints) async {
    events.add('native:unlock');
    return unlockFailure == null ? const Ok(null) : Err(unlockFailure!);
  }
}

void main() {
  const outpoint = (txId: 'aa', vout: 0);
  const row = FrozenOutpoint(outpoint, origin: 'wallet');
  late _Steps steps;
  late FreezeAuthority authority;

  setUp(() {
    steps = _Steps();
    authority = FreezeAuthority(steps)..attach(steps);
  });

  tearDown(() => authority.close());

  test(
    'a freeze takes the leases first, commits the label, then locks',
    () async {
      final result = await authority.freeze([row]);

      expect(result, isA<Ok<PolicyRevision, SyncFailure>>());
      expect(steps.events, [
        'leases:acquired',
        'label:freeze',
        'native:lock',
        'leases:released',
      ]);
      expect(steps.origins, {'wallet'});
      expect(steps.exhaustive, isFalse);
      expect(authority.snapshot?.outpoints, {outpoint});
    },
  );

  test('a lock that fails keeps the label, publishes it and fails', () async {
    steps.lockFailure = const SyncStorageFailure();

    final result = await authority.freeze([row]);

    expect(result, isA<Err<PolicyRevision, SyncFailure>>());
    expect(steps.labels.rows, {row});
    expect(authority.snapshot?.outpoints, {outpoint});
  });

  test('a busy lease fails before anything is written', () async {
    steps.leaseFailure = const SyncBusyFailure();

    final result = await authority.freeze([row]);

    expect(
      (result as Err<PolicyRevision, SyncFailure>).failure,
      isA<SyncBusyFailure>(),
    );
    expect(steps.events, isEmpty);
    expect(steps.labels.rows, isEmpty);
  });

  test('an unfreeze unlocks every store before it clears the labels', () async {
    await authority.freeze([row]);
    steps.events.clear();

    final result = await authority.unfreeze([outpoint]);

    expect(result, isA<Ok<PolicyRevision, SyncFailure>>());
    expect(steps.events, [
      'leases:acquired',
      'native:unlock',
      'label:unfreeze',
      'leases:released',
    ]);
    expect(steps.exhaustive, isTrue);
    expect(steps.labels.rows, isEmpty);
    expect(authority.snapshot?.outpoints, isEmpty);
  });

  test('an unlock that fails keeps every label', () async {
    await authority.freeze([row]);
    steps.unlockFailure = const SyncStorageFailure();
    steps.events.clear();

    final result = await authority.unfreeze([outpoint]);

    expect(result, isA<Err<PolicyRevision, SyncFailure>>());
    expect(steps.events, [
      'leases:acquired',
      'native:unlock',
      'leases:released',
    ]);
    expect(steps.labels.rows, {row});
    expect(authority.snapshot?.outpoints, {outpoint});
  });

  test('a busy lease refuses an unfreeze and keeps the label', () async {
    await authority.freeze([row]);
    steps.leaseFailure = const SyncBusyFailure();

    final result = await authority.unfreeze([outpoint]);

    expect(result, isA<Err<PolicyRevision, SyncFailure>>());
    expect(steps.labels.rows, {row});
  });
}
