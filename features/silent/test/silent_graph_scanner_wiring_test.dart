import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/bwk.dart';
import 'package:silent/src/data/bwk_sp_account_repository.dart';
import 'package:silent/src/data/datasources/bwk_sp_account_datasource.dart';
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/repositories/sp_auto_scan_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/silent_graph.dart';

import 'sp_fake_bwk.dart';
import 'sp_fakes.dart';

// The live repository as the feature graph builds it, over a fake bwk. What
// the graph hands it is what the never-scanned rule and the foreground rule
// run on: whether the scanner is wanted, and how to turn scanning off. The repository
// tests pass their own; this checks the graph's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GetIt locator;
  late FakeBwk bwk;
  late FakeSpAutoScanRepository switchRepo;
  late BwkSpAccountRepository repo;
  late StreamSubscription<Object?> listening;

  void lifecycle(AppLifecycleState state) =>
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);

  Future<Result<void, SilentFailure>> startByApp() =>
      repo.startScan(automatic: (revision: repo.scanRevision));

  setUp(() {
    lifecycle(AppLifecycleState.resumed);
    locator = GetIt.asNewInstance()..allowReassignment = true;
    SilentGraph.setup(
      locator,
      readDefaultFingerprint: (_) async => const Ok(null),
    );
    bwk = FakeBwk()..cursor = 900000;
    switchRepo = FakeSpAutoScanRepository();
    // Only what the repository talks to is swapped; the repository itself is
    // the graph's.
    locator.registerSingleton<BwkSpAccountDatasource>(bwk);
    locator.registerSingleton<SpAutoScanRepository>(switchRepo);
    repo = locator<BwkSpAccountRepository>();
    listening = repo.notifications.listen((_) {});
  });

  tearDown(() async {
    await listening.cancel();
    await bwk.events.close();
    await locator.reset();
    lifecycle(AppLifecycleState.resumed);
  });

  test('a long catch-up runs with the switch left on', () async {
    bwk.cursor = 700000;
    expect(await startByApp(), isA<Ok<void, SilentFailure>>());
    expect(bwk.scanStarts, [null]);

    bwk.events.add(const SpNotification.scanStarted(from: 700001, to: 900100));
    await pumpEventQueue();

    expect(switchRepo.isEnabledNow, isTrue);
    expect(bwk.stopCalls, 0);
    expect(repo.scanStatusNow.activity, SpScanActivity.scanning);
  });

  test('a wallet that was never scanned turns the switch off', () async {
    bwk.cursor = null;

    expect(await startByApp(), isA<Ok<void, SilentFailure>>());

    expect(bwk.scanStarts, isEmpty);
    expect(switchRepo.isEnabledNow, isFalse);
  });

  test('the scanner is wanted in front with scanning on', () async {
    await startByApp();

    expect(bwk.scanStarts, [null]);
  });

  test('the scanner is not wanted with scanning off', () async {
    await switchRepo.save(isEnabled: false);

    await startByApp();

    expect(bwk.scanStarts, isEmpty);
  });

  test('the scanner is not wanted in the background', () async {
    lifecycle(AppLifecycleState.paused);

    await startByApp();

    expect(bwk.scanStarts, isEmpty);
  });

  // The notification shade, a system prompt or the app switcher over the app.
  test('the scanner is still wanted while the app is only inactive', () async {
    lifecycle(AppLifecycleState.inactive);

    await startByApp();

    expect(bwk.scanStarts, [null]);
  });
}
