import 'dart:convert';

import 'package:bull_pages/bull_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _background = MemoryImage(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
  ),
);

void main() {
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    home: page,
  );

  OnboardingSplashView splash({
    bool loading = false,
    bool creating = false,
    bool provisioning = false,
    Widget? scene,
    void Function()? onCreate,
    void Function()? onRecover,
    void Function()? onAdvancedOptions,
  }) => OnboardingSplashView(
    loading: loading,
    creating: creating,
    provisioning: provisioning,
    setupScene: scene,
    brandName: 'Bull Bitcoin',
    tagline: 'Own your money',
    description: 'Self-custodial Bitcoin, Liquid and Lightning.',
    logo: const SizedBox(height: 48, width: 48),
    background: _background,
    createLabel: 'Create wallet',
    recoverLabel: 'Recover wallet',
    advancedOptionsLabel: 'Advanced options',
    onCreate: onCreate ?? () {},
    onRecover: onRecover ?? () {},
    onAdvancedOptions: onAdvancedOptions ?? () {},
  );

  testWidgets('the two ways in and the advanced link report their taps', (
    tester,
  ) async {
    final taps = <String>[];
    await tester.pumpWidget(
      app(
        splash(
          onCreate: () => taps.add('create'),
          onRecover: () => taps.add('recover'),
          onAdvancedOptions: () => taps.add('advanced'),
        ),
      ),
    );

    await tester.tap(find.text('Create wallet'));
    await tester.tap(find.text('Recover wallet'));
    await tester.tap(find.text('Advanced options'));
    expect(taps, ['create', 'recover', 'advanced']);
  });

  testWidgets('loading and creating replace the buttons with a progress line', (
    tester,
  ) async {
    await tester.pumpWidget(app(splash(creating: true)));

    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
    expect(find.text('Create wallet'), findsNothing);
    expect(find.text('Recover wallet'), findsNothing);
  });

  testWidgets('a provisioning screen covers the page with its own scene', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(splash(provisioning: true, scene: const Text('Creating wallets'))),
    );
    expect(find.text('Creating wallets'), findsOneWidget);
  });

  // AGENTS.md "Accessibility": the ways in are named buttons, and while a
  // wallet is provisioned the screen behind the scene is out of the tree.
  testWidgets('the ways in are named buttons, muted under the scene', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app(splash()));

    for (final label in ['Create wallet', 'Recover wallet']) {
      final button = find.bySemanticsLabel(label);
      expect(button, findsOneWidget);
      final node = tester.getSemantics(button);
      final data = node.getSemanticsData();
      expect(data.label, label);
      expect(data.tooltip, isEmpty);
      expect(node, isSemantics(label: label, isButton: true, isEnabled: true));
    }
    expect(find.bySemanticsLabel('Advanced options'), findsOneWidget);

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await tester.pumpWidget(
      app(splash(provisioning: true, scene: const Text('Creating wallets'))),
    );
    await tester.pump();
    // The scene covers the screen, so it is the only thing a reader reaches:
    // the controls and the wordmark under it leave the tree entirely.
    final announced = tester.semantics.simulatedAccessibilityTraversal().map(
      (node) => node.getSemanticsData().label,
    );
    expect(announced, contains('Creating wallets'));
    expect(announced, isNot(contains('Create wallet')));
    expect(announced, isNot(contains('Bull Bitcoin')));

    handle.dispose();
  });
}
