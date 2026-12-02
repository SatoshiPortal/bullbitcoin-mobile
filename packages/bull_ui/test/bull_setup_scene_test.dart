import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

enum ArchPose {
  working,
  ownerFailure,
  globalFailure,
  crownFailure,
  finalizing,
  success,
}

BullAppSetupScene arch(int n, int k, [ArchPose pose = ArchPose.success]) {
  final focus = n ~/ 2;
  BullSetupOwnerState state(int i) {
    if (pose == ArchPose.working ||
        pose == ArchPose.ownerFailure ||
        pose == ArchPose.globalFailure) {
      if (i > focus || i == focus && pose == ArchPose.globalFailure) {
        return BullSetupOwnerState.pending;
      }
      if (i == focus) {
        return pose == ArchPose.working
            ? BullSetupOwnerState.inFlight
            : BullSetupOwnerState.failed;
      }
    }
    return BullSetupOwnerState.admitted;
  }

  return BullAppSetupScene(
    owners: [
      for (var i = 0; i < n; i++)
        BullSetupOwner(id: 'db-$i', label: 'Owner ${i + 1}', state: state(i)),
    ],
    phases: [
      for (var i = 0; i < k; i++)
        BullSetupPhase(
          label: 'Phase ${i + 1}',
          state: pose == ArchPose.finalizing && i == k - 1
              ? BullSetupPhaseState.active
              : pose == ArchPose.finalizing || pose == ArchPose.success
              ? BullSetupPhaseState.done
              : BullSetupPhaseState.pending,
          indeterminate: i == k - 1,
        ),
    ],
    failure: switch (pose) {
      ArchPose.globalFailure => BullSetupArchFailure.centre,
      ArchPose.crownFailure => BullSetupArchFailure.crown,
      _ => null,
    },
  );
}

enum WalletPose {
  creating,
  ready,
  backupActive,
  backupDone,
  backupFailure,
  secretAbsent,
  secretGhost,
  secretFailure,
  accountFailure,
}

BullWalletSetupScene wallet(int m, [WalletPose pose = WalletPose.creating]) =>
    BullWalletSetupScene(
      accounts: [
        for (var i = 0; i < m; i++)
          BullSetupAccount(
            id: 'account-$i',
            label: 'Account ${i + 1}',
            accent: BullSetupAccent.values[i],
            state: switch (pose) {
              WalletPose.creating when i == m - 1 =>
                BullSetupAccountState.creating,
              WalletPose.accountFailure when i == m - 1 =>
                BullSetupAccountState.failed,
              WalletPose.secretAbsent ||
              WalletPose.secretGhost => BullSetupAccountState.absent,
              _ => BullSetupAccountState.ready,
            },
          ),
      ],
      secretState: switch (pose) {
        WalletPose.secretAbsent => BullSetupSecretState.absent,
        WalletPose.secretGhost => BullSetupSecretState.ghost,
        WalletPose.secretFailure => BullSetupSecretState.failed,
        _ => BullSetupSecretState.resolved,
      },
      backup: switch (pose) {
        WalletPose.backupActive => BullSetupBackupState.active,
        WalletPose.backupDone => BullSetupBackupState.done,
        WalletPose.backupFailure => BullSetupBackupState.failed,
        _ => BullSetupBackupState.none,
      },
      walletLabel: 'Wallet',
      backupLabel: 'Backup check',
    );
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Snapshots own their ordered inputs and reject ambiguous identities in debug', () {
    final source = arch(4, 3);
    final owners = source.owners.toList();
    BullAppSetupScene snapshot() =>
        BullAppSetupScene(owners: owners, phases: source.phases);
    final copy = snapshot();
    owners.add(owners.first);
    expect(snapshot, throwsAssertionError);
    expect(copy, source);
    expect(copy.owners.length, 4);
    expect(copy.phases, hasLength(3));
    expect(() => wallet(0), throwsAssertionError);
    expect(wallet(4).wallet, isFalse);
  });
  test(
    'Setup display values compare by content, including account accents',
    () {
      const first = BullSetupAccount(
        id: 'id',
        label: 'A',
        accent: BullSetupAccent.blue,
        state: BullSetupAccountState.ready,
      );
      final same = BullSetupAccount(
        id: first.id,
        label: first.label,
        accent: first.accent,
        state: first.state,
      );
      expect(first, same);
      expect(first.hashCode, same.hashCode);
      expect(
        first,
        isNot(
          const BullSetupAccount(
            id: 'id',
            label: 'A',
            accent: BullSetupAccent.teal,
            state: BullSetupAccountState.ready,
          ),
        ),
      );
      expect(wallet(2), wallet(2));
      expect(wallet(2).hashCode, wallet(2).hashCode);
    },
  );
  testWidgets('Mismatched network and setup details assert in debug', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BullPaymentAnimation(
          network: BullPaymentNetwork.bitcoin,
          phase: BullPaymentPhase.sending,
          progress: BullPaymentProgress(
            steps: const ['Storage'],
            completed: 0,
            setup: arch(1, 1),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isA<AssertionError>());
  });
  for (final count in [2, 3, 4, 24, 25]) {
    for (final phases in [0, 1]) {
      testWidgets(
        'Reduced arch with $count owners and $phases phases stays still',
        (tester) async {
          final key = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: RepaintBoundary(
                  key: key,
                  child: BullPaymentAnimation(
                    network: BullPaymentNetwork.appSetup,
                    phase: BullPaymentPhase.sending,
                    progress: BullPaymentProgress(
                      steps: const ['Storage'],
                      completed: 0,
                      setup: arch(count, phases, ArchPose.working),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  for (final network in [
    BullPaymentNetwork.appSetup,
    BullPaymentNetwork.walletSetup,
  ]) {
    testWidgets('${network.name} halfway through success', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      final app = network == BullPaymentNetwork.appSetup;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates: bullUiLocalizationsDelegates,
          home: RepaintBoundary(
            key: key,
            child: BullPaymentTransition(
              network: network,
              phase: BullPaymentPhase.success,
              status: app ? 'Storage ready' : 'Wallet ready',
              progress: BullPaymentProgress(
                steps: const ['Setup', 'Ready'],
                completed: 2,
                setup: app ? arch(15, 3) : wallet(2, WalletPose.ready),
              ),
              onDone: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.takeException(), isNull);
    });
  }
  for (final width in [360, 390]) {
    final height = width == 390 ? 844 : 780;
    for (final pose in [...ArchPose.values, ...WalletPose.values]) {
      final scale =
          pose == ArchPose.ownerFailure || pose == WalletPose.backupFailure
          ? 1.3
          : 1.0;
      testWidgets('Reduced setup ${pose.name} at $width, text scale $scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final sizes = pose is ArchPose ? [1, 15, 48] : [1, 2, 4];
        for (final size in sizes) {
          final scene = switch (pose) {
            ArchPose p => arch(
              size,
              size == 15 && p == ArchPose.success
                  ? 0
                  : size == 1
                  ? 1
                  : size == 15
                  ? 3
                  : 5,
              p,
            ),
            WalletPose p => wallet(size, p),
            _ => throw StateError('Unexpected fixture'),
          };
          final phase = scene.fault
              ? BullPaymentPhase.failed
              : [
                  ArchPose.success,
                  WalletPose.ready,
                  WalletPose.backupDone,
                ].contains(pose)
              ? BullPaymentPhase.success
              : BullPaymentPhase.sending;
          final steps = scene is BullAppSetupScene
              ? ['Storage', ...scene.phases.map((p) => p.label), 'Ready']
              : ['Secret', 'Accounts', 'Backup', 'Ready'];
          final index = phase == BullPaymentPhase.success
              ? steps.length
              : pose == ArchPose.finalizing
              ? steps.length - 2
              : scene is BullWalletSetupScene &&
                    scene.backup != BullSetupBackupState.none
              ? 2
              : scene is BullWalletSetupScene && scene.secret
              ? 1
              : 0;
          final status = switch (pose) {
            ArchPose.working => 'Preparing owner ${size ~/ 2 + 1}',
            ArchPose.ownerFailure => 'Owner ${size ~/ 2 + 1} failed',
            ArchPose.globalFailure => 'Setup stopped',
            ArchPose.crownFailure => 'Final admission paused',
            ArchPose.finalizing => 'Finishing setup',
            ArchPose.success => 'Storage ready',
            WalletPose.creating => 'Creating account $size',
            WalletPose.ready => 'Wallet ready',
            WalletPose.backupActive => 'Recording backup',
            WalletPose.backupDone => 'Backup recorded',
            WalletPose.backupFailure => 'Backup failed',
            WalletPose.secretAbsent => 'Waiting for secret',
            WalletPose.secretGhost => 'Resolving secret',
            WalletPose.secretFailure => 'Secret setup paused',
            WalletPose.accountFailure => 'Account setup paused',
            _ => throw StateError('Unexpected fixture'),
          };
          final key = GlobalKey();
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.themeData(AppThemeType.dark),
              localizationsDelegates: bullUiLocalizationsDelegates,
              home: MediaQuery(
                data: MediaQueryData(
                  size: tester.view.physicalSize,
                  disableAnimations: true,
                  textScaler: TextScaler.linear(scale),
                ),
                child: RepaintBoundary(
                  key: key,
                  child: BullPaymentTransition(
                    network: scene is BullAppSetupScene
                        ? BullPaymentNetwork.appSetup
                        : BullPaymentNetwork.walletSetup,
                    phase: phase,
                    status: status,
                    progress: BullPaymentProgress(
                      steps: steps,
                      completed: index,
                      setup: scene,
                    ),
                    onDone: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(
            find.bySemanticsLabel(RegExp(RegExp.escape(status))),
            findsWidgets,
          );
          await tester.pump(const Duration(milliseconds: 600));
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
}
