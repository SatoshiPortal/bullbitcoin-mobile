import 'package:backup_metadata/backup_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'recovery_scenario_support.dart';

void main() {
  late ScenarioRig rig;

  setUp(() async => rig = await ScenarioRig.create());
  tearDown(() async => rig.dispose());

  Future<ScenarioPhone> restoredPhone(
    String name,
    ScenarioDestination dest,
    BackupHashcoverState? copy,
  ) async {
    final phone = await rig.addPhone(name, destination: dest, backupOn: true);
    phone.sync();
    if (copy != null) await phone.restoreBackup(copy);
    await phone.activate();
    return phone;
  }

  Future<void> runS13({required bool syncBToC}) async {
    final d1 = ScenarioDestination('D1');
    final a = await rig.addPhone('A', destination: d1, backupOn: true);
    await a.activate();
    await a.payMany(12);

    final copy = d1.read();
    expect(copy?.nextCounter, 12);
    final b = await restoredPhone('B', d1.copy('D2'), copy);
    final c = await restoredPhone('C', d1.copy('D3'), copy);

    await b.payMany(3);
    if (syncBToC) c.sync();
    await c.payMany(3);

    rig.chain.expectSafe();
  }

  test(
    'S1, baseline: 10 payments with Data backup on ends at 10 without reuse',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();

      final results = await a.payMany(10);
      expect(results.map((r) => r.stateful), everyElement(isTrue));
      rig.chain.expectSafe();
      expect(dest.read()?.nextCounter, 10);
    },
  );

  test(
    'S2, phone replaced, Data backup restored first: B counters all >= 12',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();
      await a.payMany(12, publishAt: (i) => i < 6);

      final b = await restoredPhone('B', dest, dest.read());
      final bRes = await b.payMany(3);
      final bCounters = [for (final r in bRes) ...r.counters];

      expect(bCounters, everyElement(greaterThanOrEqualTo(12)));
      rig.chain.expectSafe();
    },
  );

  test(
    'S3, phone replaced, Data backup not restored: no reuse and counter never decreases',
    skip: 'footgun: S3: claimOnce overwrites destination counter 12->0 and +4 recovery reuses 10-11',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();
      await a.payMany(12, publishAt: (i) => i < 6);

      final b = await restoredPhone('B', dest, null);
      await b.payMany(3);

      rig.chain.expectSafe(monotonicDest: dest);
    },
  );

  test(
    'S4, two active phones, same destination, explicit takeover: no reuse after background write',
    skip: 'footgun: S4: background write overwrites takeover with stale holder/counter and reuses 5',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();
      await a.payMany(5);

      final b = await rig.addPhone('B');
      b.sync();
      await b.activate();
      final backup = dest.read();
      if (backup != null) await b.restoreBackup(backup);
      b.setDataBackup(dest, enabled: true);
      await b.takeOver();
      await b.payMany(2);

      await a.backgroundWrite();
      await a.pay();
      await b.pay();

      rig.chain.expectSafe();
    },
  );

  test(
    'S5, two phones, different destinations: alternating 10 payments each has no reuse',
    skip: 'footgun: S5: non-Unknown wallets on separate destinations ignore chain and reuse 15-19',
    () async {
      final d1 = ScenarioDestination('D1');
      final a = await rig.addPhone('A', destination: d1, backupOn: true);
      await a.activate();
      await a.payMany(10);

      final b = await restoredPhone('B', ScenarioDestination('D2'), null);
      for (var i = 0; i < 10; i++) {
        await a.pay();
        b.sync();
        await b.pay();
        a.sync();
      }

      rig.chain.expectSafe();
    },
  );

  test(
    'S6, cloned install: sequential then concurrent prepare before publish has no reuse',
    skip: 'footgun: S6: cloned phones share holder id so concurrent prepare reuses 4',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();
      final b = await rig.clonePhone(a, 'B');

      await a.payMany(2);
      await b.payMany(2);
      final prepared = await Future.wait([a.prepare(), b.prepare()]);
      await a.sign(prepared[0]);
      await b.sign(prepared[1]);

      rig.chain.expectSafe();
    },
  );

  test('S7, failed broadcast: signed payment not on chain gives new counters next prepare', () async {
    final dest = ScenarioDestination('D');
    final a = await rig.addPhone('A', destination: dest, backupOn: true);
    await a.activate();

    final first = await a.pay(publish: false);
    final second = await a.pay();

    expect((first.stateful, second.stateful), (true, true));
    expect(second.counters.first, greaterThan(first.counters.last));
    rig.chain.expectSafe();
  });

  test(
    'S8, crash after reserve before confirm: next prepare uses higher counters',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();

      a.crashBeforeConfirm = true;
      await expectLater(a.prepare(), throwsA(isA<ScenarioCrashError>()));
      a.crashBeforeConfirm = false;

      final next = await a.pay();
      expect(next.stateful, isTrue);
      expect(next.counters, [1]);
      rig.chain.expectSafe();
    },
  );

  test(
    'S9, multi-input tx invisible at restore, Data backup lost: no reuse',
    skip: 'footgun: S9: +4 chain margin lands inside dropped 10-input tx and reuses 24-26',
    () async {
      final a = await rig.addPhone(
        'A',
        destination: ScenarioDestination('D1'),
        backupOn: true,
      );
      await a.activate();
      await a.payMany(20);
      await a.pay(publish: false, shrincsInputs: 10);

      final b = await restoredPhone('B', ScenarioDestination('D2'), null);
      await b.payMany(3);

      rig.chain.expectSafe();
    },
  );

  test(
    'S10, takeover race: A prepares n, B restored earlier takes over and pays, A signs n',
    skip: 'footgun: S10: takeover between prepare and sign lets B reuse counter 5 before A signs',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();
      await a.payMany(5);

      final b = await rig.addPhone('B');
      b.sync();
      await b.activate();
      final backupBeforeWrite = dest.read();
      if (backupBeforeWrite != null) await b.restoreBackup(backupBeforeWrite);
      b.setDataBackup(dest, enabled: true);

      final spendA = await a.prepare();
      await b.takeOver();
      await b.pay();
      await a.sign(spendA);

      rig.chain.expectSafe();
    },
  );

  test(
    'S11, destination rolled back: B restores rolled-back backup after A drops 6-11',
    skip: 'footgun: S11: rolled-back backup plus +4 chain margin reuses dropped counters 10-11',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone('A', destination: dest, backupOn: true);
      await a.activate();
      await a.payMany(12, publishAt: (i) => i < 6);

      dest.write(
        BitcoinNetwork.regtest,
        BackupHashcoverState(
          key: scenarioKeyHex,
          nextCounter: 5,
          holder: await a.source.phoneId(),
        ),
      );
      final b = await restoredPhone('B', dest, dest.read());
      await b.payMany(3);

      rig.chain.expectSafe();
    },
  );

  test(
    'S12, exhaustion: capacity 8, 10 payments, last 2 stateless and no reuse',
    () async {
      final dest = ScenarioDestination('D');
      final a = await rig.addPhone(
        'A',
        destination: dest,
        backupOn: true,
        capacity: 8,
      );
      await a.activate();

      final results = await a.payMany(10);
      expect(results.take(8).map((r) => r.stateful), everyElement(isTrue));
      expect(results.skip(8).map((r) => r.stateful), everyElement(isFalse));
      rig.chain.expectSafe();
    },
  );

  test(
    'S13, one backup restored on two phones, different destinations (unsynced): no reuse',
    skip: 'footgun: S13: two phones restoring one backup to separate destinations both jump to 16-18',
    () async {
      await runS13(syncBToC: false);
    },
  );

  test('S13 variant 2, one backup restored on two phones, C syncs B transactions: no reuse', () async {
    await runS13(syncBToC: true);
  });
}
