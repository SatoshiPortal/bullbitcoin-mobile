import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget page) => MaterialApp(
    theme: ThemeData(
      extensions: testBullExtensions,
      textTheme: testBullTypography.toTextTheme(),
    ),
    home: page,
  );

  OnboardingSplashPage splash({
    bool loading = false,
    bool creating = false,
    bool provisioning = false,
    Widget? scene,
    void Function()? onCreate,
    void Function()? onRecover,
  }) => OnboardingSplashPage(
    loading: loading,
    creating: creating,
    provisioning: provisioning,
    setupScene: scene,
    headline: 'Own your money',
    logo: const SizedBox(key: Key('logo'), height: 48, width: 48),
    createLabel: 'Create wallet',
    recoverLabel: 'Recover wallet',
    onCreate: onCreate ?? () {},
    onRecover: onRecover ?? () {},
  );

  testWidgets('the launch layout: pattern, logo, wordmark, two ways in', (
    tester,
  ) async {
    await tester.pumpWidget(app(splash()));

    expect(find.byType(BullLaunchShell), findsOneWidget);
    expect(find.byType(BullPatternBackground), findsOneWidget);
    // One word per line, read as one header in its original casing.
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.bySemanticsLabel('Own your money')),
      isSemantics(label: 'Own your money', isHeader: true),
    );
    handle.dispose();
    final wordmarkText = find.text('OWN\nYOUR\nMONEY');
    expect(wordmarkText, findsOneWidget);
    final style = tester.widget<Text>(wordmarkText).style;
    expect(style?.fontSize, 92);
    expect(style?.letterSpacing, 0.2);
    expect(style?.height, 0.92);
    // The logo sits above the wordmark, which sits above the actions.
    final logo = tester.getRect(find.byKey(const Key('logo')));
    final wordmark = tester.getRect(wordmarkText);
    final create = tester.getRect(find.text('CREATE WALLET'));
    final recover = tester.getRect(find.text('RECOVER WALLET'));
    expect(logo.bottom, lessThanOrEqualTo(wordmark.top));
    expect(wordmark.bottom, lessThanOrEqualTo(create.top));
    expect(create.bottom, lessThanOrEqualTo(recover.top));
    // Create is the one filled action; Recover is the outlined one on dark.
    final buttons = tester.widgetList<BullButton>(find.byType(BullButton));
    expect(buttons.map((b) => (b.label, b.uppercase)), [
      ('Create wallet', true),
      ('Recover wallet', true),
    ]);
    expect(buttons.last.outlined, isTrue);
    expect(buttons.first.outlined, isFalse);
    // The advanced-options link and the old brand copy are gone.
    expect(find.byType(BullAdvancedOptionsLink), findsNothing);
  });

  testWidgets('the two ways in report their taps', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(
      app(
        splash(
          onCreate: () => taps.add('create'),
          onRecover: () => taps.add('recover'),
        ),
      ),
    );

    await tester.tap(find.text('CREATE WALLET'));
    await tester.tap(find.text('RECOVER WALLET'));
    expect(taps, ['create', 'recover']);
  });

  for (final (name, busy) in [
    ('loading', splash(loading: true)),
    ('creating', splash(creating: true)),
  ]) {
    testWidgets('$name replaces the buttons with a progress line', (
      tester,
    ) async {
      await tester.pumpWidget(app(busy));

      expect(find.byType(BullFadingLinearProgress), findsOneWidget);
      expect(find.byType(BullButton), findsNothing);
      expect(find.text('CREATE WALLET'), findsNothing);
      expect(find.text('RECOVER WALLET'), findsNothing);
      expect(find.text('OWN\nYOUR\nMONEY'), findsOneWidget);
    });
  }

  testWidgets('a provisioning screen covers the page with its own scene', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(splash(provisioning: true, scene: const Text('Creating wallets'))),
    );
    expect(find.text('Creating wallets'), findsOneWidget);
    expect(
      tester.getRect(find.byType(Positioned)),
      tester.getRect(find.byType(OnboardingSplashPage)),
    );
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
    expect(find.bySemanticsLabel('Advanced options'), findsNothing);

    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await tester.pumpWidget(
      app(splash(provisioning: true, scene: const Text('Creating wallets'))),
    );
    await tester.pump();
    // The scene covers the screen, so it is the only thing a reader reaches:
    // the controls and the wordmark under it leave the tree entirely.
    final announced = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((node) => node.getSemanticsData().label)
        .toList();
    expect(announced, contains('Creating wallets'));
    expect(announced, isNot(contains('Create wallet')));
    expect(announced, isNot(contains('Recover wallet')));
    expect(announced, isNot(contains('Own your money')));

    handle.dispose();
  });
}
