import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/recoverbull/vault_timeline.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _step = 1 / 30;

void play(
  VaultTimeline timeline,
  double seconds, {
  BullVaultProgress progress = .working,
  BullVaultFailure? failure,
}) {
  for (var t = 0.0; t < seconds; t += _step) {
    timeline.advance(_step, progress, failure);
  }
}

List<({String title, String description})> captionsOf(int n) => [
  for (var i = 0; i < n; i++) (title: 'Step $i', description: 'About $i'),
];

void main() {
  group('timeline gates', () {
    test('recover holds at the key server until the key is ready', () {
      final timeline = VaultTimeline(.recover);
      play(timeline, 30);
      expect(timeline.playhead, closeTo(2.5, 1e-6));
      expect(timeline.held, isTrue);
      expect(timeline.step, 1);
      expect(timeline.terminal, VaultTerminal.none);
      play(timeline, 30, progress: .keyReady);
      expect(timeline.playhead, closeTo(8.7, 1e-6));
      expect(timeline.held, isTrue);
      expect(timeline.step, 5);
      expect(timeline.terminal, VaultTerminal.none);
      play(timeline, 30, progress: .done);
      expect(timeline.terminal, VaultTerminal.success);
    });

    test('create holds in the last step until done', () {
      final timeline = VaultTimeline(.create);
      play(timeline, 30);
      expect(timeline.playhead, closeTo(10.1, 1e-6));
      expect(timeline.held, isTrue);
      play(timeline, 30, progress: .keyReady);
      expect(timeline.terminal, VaultTerminal.none);
      play(timeline, 30, progress: .done);
      expect(timeline.terminal, VaultTerminal.success);
      expect(timeline.playhead, closeTo(10.9, 1e-6));
    });

    test('an early confirmation does not make the playhead jump', () {
      final timeline = VaultTimeline(.recover);
      play(timeline, 1);
      final before = timeline.playhead;
      timeline.advance(_step, .done, null);
      expect(timeline.playhead - before, closeTo(_step, 1e-9));
      expect(timeline.terminal, VaultTerminal.none);
      play(timeline, 5, progress: .done);
      expect(timeline.terminal, VaultTerminal.none);
      play(timeline, 10, progress: .done);
      expect(timeline.terminal, VaultTerminal.success);
    });

    test('vaultOpened ends after vault decrypted, without the last step', () {
      final timeline = VaultTimeline(.recover);
      play(timeline, 30, progress: .vaultOpened);
      expect(timeline.terminal, VaultTerminal.opened);
      expect(timeline.playhead, closeTo(8.6, 1e-6));
      expect(timeline.nodes.take(5), everyElement(VaultNodeState.done));
      expect(timeline.nodes.last, VaultNodeState.later);
    });

    test('revealKey and the key-only flows have three steps', () {
      final reveal = VaultTimeline(.revealKey);
      expect(reveal.count, 3);
      play(reveal, 30);
      expect(reveal.playhead, closeTo(2.5, 1e-6));
      play(reveal, 30, progress: .keyReady);
      expect(reveal.terminal, VaultTerminal.success);
      expect(reveal.playhead, closeTo(5.2, 1e-6));
      expect(reveal.nodes, everyElement(VaultNodeState.done));
      for (final flow in [
        BullVaultFlow.unlockWithKey,
        BullVaultFlow.verifyWithKey,
      ]) {
        final timeline = VaultTimeline(flow);
        expect(timeline.count, 3);
        expect(timeline.playhead, 5.2);
        expect(timeline.step, 0);
        play(timeline, 30);
        expect(timeline.playhead, closeTo(8.7, 1e-6));
        expect(timeline.step, 2);
        play(timeline, 30, progress: .done);
        expect(timeline.terminal, VaultTerminal.success);
      }
    });
  });

  group('timeline failures', () {
    void freezes(
      BullVaultFlow flow,
      BullVaultFailure failure,
      double at,
      int mark, {
      bool explicit = false,
    }) {
      test('$flow $failure freezes at $at', () {
        final timeline = VaultTimeline(flow);
        play(timeline, 30, failure: failure);
        expect(timeline.terminal, VaultTerminal.failure);
        expect(timeline.playhead, closeTo(at, 1e-6));
        expect(timeline.nodes[mark], VaultNodeState.failed);
        expect(timeline.scene.failure, failure);
        final before = timeline.playhead;
        play(timeline, 5, failure: failure);
        expect(timeline.playhead, before);
        expect(timeline.settled, isTrue);
        if (explicit) {
          expect(
            timeline.nodes.where((n) => n == VaultNodeState.failed),
            hasLength(1),
          );
          expect(
            timeline.nodes.where((n) => n == VaultNodeState.done),
            hasLength(timeline.count - 1),
          );
        }
      });
    }

    freezes(.recover, .wrongPassword, 2.5, 1);
    freezes(.recover, .rateLimited, 2.5, 1);
    freezes(.recover, .decrypt, 7.55, 4);
    freezes(.create, .keyServer, 9.75, 5);
    freezes(.create, .storage, 10.7, 2, explicit: true);

    test('a resumed create replays only the final write', () {
      final timeline = VaultTimeline(.create, resume: true);
      expect(timeline.playhead, closeTo(10.1, 1e-6));
      expect(timeline.nodes.take(5), everyElement(VaultNodeState.done));
      expect(timeline.nodes[5], VaultNodeState.current);
      play(timeline, 30);
      expect(timeline.playhead, closeTo(10.1, 1e-6));
      expect(timeline.terminal, VaultTerminal.none);
      play(timeline, 30, failure: .storage);
      expect(timeline.terminal, VaultTerminal.failure);
      expect(timeline.nodes[2], VaultNodeState.failed);

      final retried = VaultTimeline(.create, resume: true);
      play(retried, 30, progress: .done);
      expect(retried.terminal, VaultTerminal.success);
      expect(retried.playhead, closeTo(10.9, 1e-6));
      retried.settle(.working, null);
      expect(retried.playhead, greaterThanOrEqualTo(10.1 - 1e-6));
    });

    test('create keyServer does not show the vault as saved', () {
      final timeline = VaultTimeline(.create);
      play(timeline, 30, failure: .keyServer);
      expect(timeline.nodes, [
        VaultNodeState.done,
        VaultNodeState.done,
        VaultNodeState.later,
        VaultNodeState.done,
        VaultNodeState.done,
        VaultNodeState.failed,
      ]);
    });

    test('a failure keeps playing until its step, never rewinds', () {
      final timeline = VaultTimeline(.recover);
      play(timeline, 1, failure: .decrypt);
      expect(timeline.terminal, VaultTerminal.none);
      expect(timeline.playhead, closeTo(1, _step));
    });

    test('a late failure freezes at the current playhead', () {
      final timeline = VaultTimeline(.recover);
      play(timeline, 30, progress: .keyReady);
      expect(timeline.playhead, closeTo(8.7, 1e-6));
      play(timeline, 1, progress: .keyReady, failure: .decrypt);
      expect(timeline.terminal, VaultTerminal.failure);
      expect(timeline.playhead, closeTo(8.7, 1e-6));
      expect(timeline.nodes[4], VaultNodeState.failed);
      expect(timeline.scene.failure, BullVaultFailure.other);
    });

    test('other freezes at the gated step', () {
      final timeline = VaultTimeline(.recover);
      play(timeline, 30);
      play(timeline, 1, failure: .other);
      expect(timeline.terminal, VaultTerminal.failure);
      expect(timeline.nodes[1], VaultNodeState.failed);
      expect(timeline.playhead, closeTo(2.5, 1e-6));
    });
  });

  group('timeline reduced motion', () {
    test('settles on the furthest pose the gates allow', () {
      final timeline = VaultTimeline(.recover)..settle(.working, null);
      expect(timeline.playhead, closeTo(2.5, 1e-6));
      expect(timeline.terminal, VaultTerminal.none);
      timeline.settle(.keyReady, null);
      expect(timeline.playhead, closeTo(8.7, 1e-6));
      timeline.settle(.vaultOpened, null);
      expect(timeline.terminal, VaultTerminal.opened);
      expect(timeline.playhead, closeTo(8.6, 1e-6));
      timeline.settle(.done, null);
      expect(timeline.terminal, VaultTerminal.success);
      expect(timeline.playhead, closeTo(10.4, 1e-6));
      expect(timeline.playhead, closeTo(10.4, 1e-6));
      timeline.settle(.working, .wrongPassword);
      expect(timeline.terminal, VaultTerminal.failure);
    });
  });

  group('widget', () {
    Future<void> mount(
      WidgetTester tester, {
      BullVaultFlow flow = .recover,
      BullVaultProgress progress = .working,
      BullVaultFailure? failure,
      bool reduce = false,
      VoidCallback? onFinished,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        home: Scaffold(
          body: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
              child: SingleChildScrollView(
                child: BullRecoverBullVault(
                  flow: flow,
                  progress: progress,
                  failure: failure,
                  steps: [for (var i = 0; i < 6; i++) 'Label $i'],
                  captions: captionsOf(6),
                  outcome: (title: 'Outcome', description: 'Result text'),
                  onFinished: onFinished,
                  actions: const [Text('Retry')],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> pumpFor(WidgetTester tester, double seconds) async {
      for (var t = 0.0; t < seconds; t += .1) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('the outcome replaces the step caption only at the end', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var finished = 0;
      await mount(tester, onFinished: () => finished++);
      await tester.pump();
      expect(find.bySemanticsLabel('Step 0'), findsOneWidget);
      await pumpFor(tester, 5);
      expect(find.text('Step 1'), findsOneWidget);
      expect(find.text('OUTCOME'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      await mount(tester, progress: .done, onFinished: () => finished++);
      await pumpFor(tester, 4);
      expect(find.text('OUTCOME'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(finished, 0);
      await pumpFor(tester, 4.1);
      expect(find.bySemanticsLabel('Outcome'), findsOneWidget);
      expect(find.text('Result text'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(finished, 0);
      await pumpFor(tester, 1.8);
      expect(finished, 1);
      await pumpFor(tester, 3);
      expect(finished, 1);
      semantics.dispose();
    });

    testWidgets('a failure is shown after its pose settles', (tester) async {
      var finished = 0;
      await mount(
        tester,
        failure: .wrongPassword,
        onFinished: () => finished++,
      );
      await pumpFor(tester, 2);
      expect(find.text('Outcome'), findsNothing);
      await pumpFor(tester, 1.5);
      expect(find.text('Outcome'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await pumpFor(tester, 3);
      expect(finished, 1);
    });

    testWidgets('reduced motion paints without a ticker and finishes', (
      tester,
    ) async {
      var finished = 0;
      await mount(
        tester,
        progress: .done,
        reduce: true,
        onFinished: () => finished++,
      );
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.text('OUTCOME'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(finished, 0);
      await tester.pump(const Duration(milliseconds: 1700));
      expect(finished, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(finished, 1);
    });

    testWidgets('reduced motion shows the furthest allowed step', (
      tester,
    ) async {
      await mount(tester, reduce: true);
      await tester.pump();
      expect(find.text('Step 1'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });
  });
}
