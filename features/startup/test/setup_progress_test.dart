import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:material_ui/material_ui.dart';
import 'package:startup/generated/l10n/startup_localizations.dart';
import 'package:startup/startup.dart';
import 'package:startup/src/views/setup_progress_view.dart';

void main() {
  test('migration completes only when an owner starts or is skipped', () {
    final controller = StartupProgressController(mount: (_) {});
    controller.observe(
      StorageCutoverStarted(['a', 'b'], false, admittedOwnerIds: ['a']),
    );
    expect(controller.migrationDone, isFalse);
    expect(
      startupScene(
        controller,
        lookupStartupLocalizations(const Locale('en')),
      ).owners.first.state,
      BullSetupOwnerState.admitted,
    );
    controller.observe(const StorageCutoverOwnerSkippedAdmitted('a'));
    expect(controller.migrationDone, isTrue);
    controller.close();
  });

  testWidgets('inventory retry on fast path does not await a replaced root', (
    tester,
  ) async {
    final controller = StartupProgressController(mount: (_) {});
    controller.showPreparing();
    controller.inventoryAttempt();
    controller.inventoryFailed();
    controller.inventoryAttempt();
    var finished = false;
    controller.finish().then((_) => finished = true);
    await tester.pump();
    expect(finished, isTrue);
    expect(controller.inventoryFailure, isFalse);
    controller.close();
  });

  testWidgets('finish shows success and waits for the animation callback', (
    tester,
  ) async {
    final mounts = <Widget>[];
    final controller = StartupProgressController(mount: mounts.add);
    controller.showPreparing();
    var finished = false;
    controller.finish().then((_) => finished = true);
    await tester.pump();
    expect(controller.success, isTrue);
    expect(finished, isFalse);
    controller.animationDone(reducedMotion: false);
    await tester.pump();
    expect(finished, isTrue);
    controller.close();
  });

  testWidgets('startup waits for the filled arch and releases on completion', (
    tester,
  ) async {
    final controller = StartupProgressController(mount: (_) {});
    controller.showPreparing();
    controller.observe(StorageCutoverStarted(['a'], false));
    controller.observe(
      const StorageCutoverOwnerAdmitted('a', OwnerOrigin.fresh),
    );
    controller.observe(const StorageCutoverCompleted());
    controller.inventoryOpened();
    await tester.pumpWidget(StartupProgressView(controller: controller));
    await tester.pump();
    var finished = false;
    controller.finish().then((_) => finished = true);
    await tester.pump();
    expect(find.text('READY'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2584));
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(finished, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.close();
  });

  testWidgets('finish times out and skips waiting without a root', (
    tester,
  ) async {
    final controller = StartupProgressController(mount: (_) {});
    var finished = false;
    controller.finish().then((_) => finished = true);
    await tester.pump();
    expect(finished, isTrue);
    controller.showPreparing();
    finished = false;
    controller.finish().then((_) => finished = true);
    await tester.pump(const Duration(milliseconds: 2999));
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(finished, isTrue);
    controller.close();
  });

  testWidgets('reduced motion holds the final pose for 500 ms', (tester) async {
    final controller = StartupProgressController(mount: (_) {});
    controller.showPreparing();
    var finished = false;
    controller.finish().then((_) => finished = true);
    controller.animationDone(reducedMotion: true);
    await tester.pump(const Duration(milliseconds: 499));
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(finished, isTrue);
    controller.close();
  });

  testWidgets('renders an empty setup scene', (tester) async {
    final controller = StartupProgressController(mount: (_) {});
    await tester.pumpWidget(StartupProgressView(controller: controller));
    await tester.pump(const Duration(seconds: 1));
    final transition = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect((transition.progress?.setup as BullAppSetupScene).owners, isEmpty);
    expect(transition.status, 'Preparing migration');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.close();
  });

  test('preparing mounts once and retains the root when storage starts', () {
    final mounts = <Widget>[];
    final controller = StartupProgressController(mount: mounts.add);
    controller.showPreparing();
    controller.showPreparing();
    expect(mounts, hasLength(1));
    controller.observe(StorageCutoverStarted(['secrets'], false));
    controller.observe(const StorageCutoverOwnerStarted('secrets'));
    expect(mounts, hasLength(1));
    expect(
      startupScene(
        controller,
        lookupStartupLocalizations(const Locale('en')),
      ).owners.single.state,
      BullSetupOwnerState.inFlight,
    );
    controller.close();
  });

  testWidgets('mounted fast path finishes without inventing owner events', (
    tester,
  ) async {
    final mounts = <Widget>[];
    final controller = StartupProgressController(mount: mounts.add);
    controller.showPreparing();
    controller.inventoryOpened();
    expect(mounts, hasLength(1));
    expect(controller.inventoryOpen, isTrue);
    await tester.pumpWidget(mounts.single);
    await tester.pump();
    var finished = false;
    controller.finish().then((_) => finished = true);
    await tester.pump();
    expect(find.text('READY'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2585));
    expect(finished, isTrue);
    expect(controller.owners, isEmpty);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.close();
  });

  test(
    'maps owner facts and global failures without assuming a fixed manifest',
    () {
      final mounts = <Widget>[];
      final controller = StartupProgressController(mount: mounts.add);
      final loc = lookupStartupLocalizations(const Locale('en'));
      expect(mounts, isEmpty);
      controller.observe(const StorageCutoverFailed());
      expect(
        startupScene(controller, loc).failure,
        BullSetupArchFailure.centre,
      );
      controller.observe(StorageCutoverStarted(['unknown', 'b', 'c'], true));
      expect(mounts, hasLength(1));
      controller.observe(const StorageCutoverOwnerSkippedAdmitted('unknown'));
      controller.observe(const StorageCutoverOwnerStarted('b'));
      expect(mounts, hasLength(1));
      controller.observe(
        const StorageCutoverOwnerAdmitted('b', OwnerOrigin.fresh),
      );
      controller.observe(const StorageCutoverOwnerStarted('c'));
      controller.observe(
        const StorageCutoverOwnerAdmitted('c', OwnerOrigin.legacy),
      );
      var scene = startupScene(controller, loc);
      expect(scene.owners.map((owner) => owner.state), [
        BullSetupOwnerState.admitted,
        BullSetupOwnerState.admitted,
        BullSetupOwnerState.admitted,
      ]);
      expect(scene.owners.first.label, loc.setupOwnerOther);
      controller.observe(const StorageCutoverCompleted());
      controller.inventoryOpened();
      scene = startupScene(controller, loc);
      expect(scene.phases.first.state, BullSetupPhaseState.done);
      expect(scene.phases.last.indeterminate, isTrue);
      controller.observe(const StorageCutoverFailed());
      expect(
        startupScene(controller, loc).failure,
        BullSetupArchFailure.centre,
      );
      controller.close();
    },
  );

  test('retry resets state and late events after closure are ignored', () {
    final mounts = <Widget>[];
    final controller = StartupProgressController(mount: mounts.add);
    final loc = lookupStartupLocalizations(const Locale('en'));
    controller.observe(StorageCutoverStarted(['a'], false));
    controller.observe(const StorageCutoverOwnerStarted('a'));
    controller.observe(const StorageCutoverFailed(ownerId: 'a'));
    expect(
      startupScene(controller, loc).owners.single.state,
      BullSetupOwnerState.failed,
    );
    expect(startupScene(controller, loc).fault, isTrue);
    controller.observe(StorageCutoverStarted(['b'], false));
    expect(mounts, hasLength(1));
    controller.observe(const StorageCutoverOwnerStarted('b'));
    expect(mounts, hasLength(2));
    controller.close();
    controller.observe(StorageCutoverStarted(['c'], true));
    controller.observe(const StorageCutoverOwnerStarted('c'));
    expect(mounts, hasLength(2));
  });

  test('French labels and migration status are localized', () {
    final loc = lookupStartupLocalizations(const Locale('fr'));
    final controller = StartupProgressController(mount: (_) {});
    controller.observe(StorageCutoverStarted(['secrets'], true));
    controller.observe(const StorageCutoverOwnerStarted('secrets'));
    final scene = startupScene(controller, loc);
    expect(scene.owners.single.label, 'Clés');
    expect(loc.setupPreparingMigration, 'Préparation de la migration');
    controller.close();
  });

  testWidgets(
    'closing while mounted keeps listeners valid until root replacement',
    (tester) async {
      final controller = StartupProgressController(mount: (_) {});
      controller.observe(StorageCutoverStarted(['secrets'], false));
      controller.observe(const StorageCutoverOwnerStarted('secrets'));
      await tester.pumpWidget(StartupProgressView(controller: controller));
      await tester.pump();
      controller.close();
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('owner failure renders the failed pose', (tester) async {
    final controller = StartupProgressController(mount: (_) {});
    controller.observe(StorageCutoverStarted(['secrets'], false));
    controller.observe(const StorageCutoverOwnerStarted('secrets'));
    controller.observe(const StorageCutoverFailed(ownerId: 'secrets'));
    await tester.pumpWidget(StartupProgressView(controller: controller));
    await tester.pump();
    final transition = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect(transition.phase, BullPaymentPhase.failed);
    expect(transition.status, 'Database paused');
    expect(find.text('DATABASE'), findsOneWidget);
    expect(
      (transition.progress?.setup as BullAppSetupScene).owners.single.state,
      BullSetupOwnerState.failed,
    );
    controller.close();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('storage heading advances after admitted owners', (tester) async {
    final controller = StartupProgressController(mount: (_) {});
    controller.observe(StorageCutoverStarted(['a', 'b', 'c'], false));
    controller.observe(const StorageCutoverOwnerSkippedAdmitted('a'));
    controller.observe(const StorageCutoverOwnerStarted('b'));
    controller.observe(
      const StorageCutoverOwnerAdmitted('b', OwnerOrigin.fresh),
    );
    controller.observe(const StorageCutoverOwnerStarted('c'));
    await tester.pumpWidget(StartupProgressView(controller: controller));
    await tester.pump();
    expect(find.text('PREPARING YOUR APP...'), findsOneWidget);
    expect(find.text('DATABASE'), findsOneWidget);
    controller.observe(
      const StorageCutoverOwnerAdmitted('c', OwnerOrigin.legacy),
    );
    controller.observe(const StorageCutoverCompleted());
    await tester.pump();
    expect(
      tester
          .widget<BullPaymentTransition>(find.byType(BullPaymentTransition))
          .status,
      'Wallet inventory',
    );
    controller.close();
    await tester.pumpWidget(const SizedBox());
  });

  for (final count in [1, 15, 30]) {
    test('maps $count owners in coordinator order', () {
      final controller = StartupProgressController(mount: (_) {});
      final loc = lookupStartupLocalizations(const Locale('en'));
      final ids = List.generate(count, (index) => 'owner-$index');
      controller.observe(StorageCutoverStarted(ids, false));
      controller.observe(StorageCutoverOwnerStarted(ids.last));
      final scene = startupScene(controller, loc);
      expect(scene.owners.map((owner) => owner.id), ids);
      expect(scene.owners.last.state, BullSetupOwnerState.inFlight);
      expect(
        scene.owners.every((owner) => owner.label == loc.setupOwnerOther),
        isTrue,
      );
      controller.close();
    });
  }

  test('fast path and terminal phases never mount or delay the caller', () {
    final mounts = <Widget>[];
    final controller = StartupProgressController(mount: mounts.add);
    controller.inventoryOpened();
    expect(mounts, isEmpty);
    controller.observe(StorageCutoverStarted(['a'], false));
    controller.observe(const StorageCutoverOwnerStarted('a'));
    controller.observe(
      const StorageCutoverOwnerAdmitted('a', OwnerOrigin.fresh),
    );
    controller.observe(const StorageCutoverCompleted());
    expect(controller.storageAdmitted, isTrue);
    expect(controller.inventoryOpen, isFalse);
    controller.inventoryOpened();
    expect(controller.inventoryOpen, isTrue);
    final loc = lookupStartupLocalizations(const Locale('en'));
    final scene = startupScene(controller, loc);
    expect(scene.phases.first.state, BullSetupPhaseState.done);
    expect(scene.phases.last.state, BullSetupPhaseState.active);
    expect(scene.phases.last.indeterminate, isTrue);
    controller.close();
    controller.inventoryOpened();
    expect(mounts, hasLength(1));
  });

  testWidgets('progress root exposes the setup status with reduced motion', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(
          disableAnimations: true,
          reduceMotion: true,
        );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final controller = StartupProgressController(mount: (_) {});
    controller.observe(StorageCutoverStarted(['unknown'], false));
    controller.observe(const StorageCutoverOwnerStarted('unknown'));
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: StartupProgressView(controller: controller),
      ),
    );
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.hasRunningAnimations, isFalse);
    expect(
      find.bySemanticsLabel(RegExp(r'Preparing your app\.\.\.')),
      findsWidgets,
    );
    expect(find.byType(BullPaymentTransition), findsOneWidget);
    final transition = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect(transition.status, 'Preparing your app...');
    controller.observe(
      const StorageCutoverOwnerAdmitted('unknown', OwnerOrigin.fresh),
    );
    controller.observe(const StorageCutoverCompleted());
    controller.inventoryOpened();
    await tester.pump();
    expect(
      tester
          .widget<BullPaymentTransition>(find.byType(BullPaymentTransition))
          .status,
      'Finalizing',
    );
    expect(
      tester
          .widget<BullPaymentTransition>(find.byType(BullPaymentTransition))
          .statusTag,
      isNull,
    );
    expect(find.bySemanticsLabel(RegExp('Finalizing')), findsWidgets);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    controller.close();
  });
}
