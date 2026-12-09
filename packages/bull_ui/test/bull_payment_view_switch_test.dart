import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

/// WCAG contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  final lighter = first > second ? first : second;
  final darker = first > second ? second : first;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  PreferredSizeWidget sceneHeader(BuildContext context, String title) =>
      PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: BullTopBar(title: title, onAction: () {}),
      );

  testWidgets('a page header uses the dark scene foreground in a light app', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: BullPaymentTransition(
          network: BullPaymentNetwork.bitcoin,
          phase: BullPaymentPhase.sending,
          status: 'Sending',
          headerBuilder: sceneHeader,
          onDone: () {},
        ),
      ),
    );
    final darkText = AppTheme.themeData(AppThemeType.dark)
        .extension<BullTheme>()
        ?.text;
    final bar = find.byType(BullTopBar);
    final title = find.descendant(of: bar, matching: find.text('Send'));
    final close = find.descendant(of: bar, matching: find.byType(IconButton));
    expect(darkText, isNotNull);
    expect(tester.widget<Text>(title).style?.color, darkText);
    expect(tester.widget<IconButton>(close).color, darkText);
  });

  test('a page header cannot also provide the default back button', () {
    expect(
      () => BullPaymentTransition(
        network: BullPaymentNetwork.bitcoin,
        phase: BullPaymentPhase.sending,
        status: 'Sending',
        headerBuilder: sceneHeader,
        onBack: () {},
        onDone: () {},
      ),
      throwsAssertionError,
    );
  });

  testWidgets('a standalone payment keeps its back arrow and inline badge', (
    tester,
  ) async {
    var backs = 0;
    await tester.pumpWidget(
      wrapWithTheme(
        BullPaymentTransition(
          network: BullPaymentNetwork.bitcoin,
          phase: BullPaymentPhase.sending,
          title: 'Standalone payment',
          status: 'Sending',
          onBack: () => backs++,
          onDone: () {},
        ),
      ),
    );
    final back = find.byType(BackButton);
    final title = find.text('Standalone payment');
    final badge = find.text('BITCOIN');
    expect(find.byType(BullTopBar), findsNothing);
    expect(
      tester.getCenter(badge).dy,
      closeTo(tester.getCenter(title).dy, 0.01),
    );
    expect(tester.getCenter(back).dx, lessThan(tester.getCenter(title).dx));
    await tester.tap(back);
    expect(backs, 1);
  });

  testWidgets(
    'small scaled payment keeps both controls and content reachable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 457);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var selected = '';
      await tester.pumpWidget(
        wrapWithTheme(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 457),
              textScaler: TextScaler.linear(1.5),
            ),
            child: BullPaymentViews(
              showingStatus: true,
              switcher: BullPaymentViewSwitch(
                showingStatus: true,
                statusLabel: 'Transaction',
                detailsLabel: 'Details',
                semanticsLabel: 'Views',
                onStatus: () => selected = 'transaction',
                onDetails: () => selected = 'details',
              ),
              views: BullPaymentTransition(
                network: BullPaymentNetwork.bitcoin,
                phase: BullPaymentPhase.sending,
                status: 'Payment in progress',
                progress: BullPaymentProgress(
                  steps: [
                    'Payment detected',
                    'Negotiation',
                    'Broadcasted',
                    'Confirmed',
                  ],
                  completed: 2,
                ),
                onDone: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Details'));
      expect(selected, 'details');
      expect(tester.takeException(), isNull);
    },
  );

  Widget switcher({required bool showingStatus, required List<String> taps}) =>
      wrapWithTheme(
        BullPaymentViewSwitch(
          showingStatus: showingStatus,
          statusLabel: 'Status',
          detailsLabel: 'Details',
          semanticsLabel: 'Views',
          onStatus: () => taps.add('status'),
          onDetails: () => taps.add('details'),
        ),
      );

  testWidgets('the shown view is the primary button', (tester) async {
    await tester.pumpWidget(switcher(showingStatus: true, taps: []));
    final buttons = tester
        .widgetList<BullToolButton>(find.byType(BullToolButton))
        .toList();
    expect(buttons.map((b) => b.label), ['Status', 'Details']);
    expect(buttons.map((b) => b.primary), [true, false]);

    await tester.pumpWidget(switcher(showingStatus: false, taps: []));
    final flipped = tester
        .widgetList<BullToolButton>(find.byType(BullToolButton))
        .toList();
    expect(flipped.map((b) => b.primary), [false, true]);
  });

  testWidgets('each button reports its own view', (tester) async {
    final taps = <String>[];
    await tester.pumpWidget(switcher(showingStatus: true, taps: taps));
    await tester.tap(find.text('Details'));
    await tester.tap(find.text('Status'));
    expect(taps, ['details', 'status']);
  });

  testWidgets('buttons are selected buttons and the group is named', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(switcher(showingStatus: true, taps: []));
    expect(
      tester.getSemantics(find.text('Status')),
      matchesSemantics(
        label: 'Status',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        hasEnabledState: true,
        isEnabled: true,
      ),
    );
    expect(find.bySemanticsLabel('Views'), findsOneWidget);
    handle.dispose();
  });

  group('BullPaymentViews', () {
    for (final themeType in [AppThemeType.light, AppThemeType.dark]) {
      testWidgets('bar follows $themeType and the selected view', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final theme = AppTheme.themeData(themeType);
        final themeColors = theme.extension<BullTheme>()!;
        const dark = AppColors.dark;
        Widget screen(bool showingStatus) => MaterialApp(
          theme: theme,
          home: BullPaymentViews(
            showingStatus: showingStatus,
            switcher: BullPaymentViewSwitch(
              showingStatus: showingStatus,
              statusLabel: 'Status',
              detailsLabel: 'Details',
              semanticsLabel: 'Views',
              onStatus: () {},
              onDetails: () {},
            ),
            views: const SizedBox.expand(key: ValueKey('scene')),
          ),
        );
        Rect? selectorRect;
        Rect? sceneRect;
        for (final showingStatus in [true, false]) {
          await tester.pumpWidget(screen(showingStatus));
          final switchFinder = find.byType(BullPaymentViewSwitch);
          final surface = tester.widget<ColoredBox>(
            find
                .ancestor(of: switchFinder, matching: find.byType(ColoredBox))
                .first,
          );
          // Status: OLED black in both themes. Details: the theme background.
          expect(
            surface.color,
            showingStatus ? dark.background : themeColors.background,
          );
          expect(dark.background, const Color(0xFF000000));
          // The buttons are dark on the scene, themed on Details.
          final palette = showingStatus
              ? AppTheme.themeData(AppThemeType.dark).extension<BullTheme>()!
              : themeColors;
          final selected = showingStatus ? 'Status' : 'Details';
          final secondary = showingStatus ? 'Details' : 'Status';
          Material materialFor(String label) => tester.widget<Material>(
            find
                .descendant(
                  of: find.widgetWithText(BullToolButton, label),
                  matching: find.byType(Material),
                )
                .first,
          );
          expect(materialFor(selected).color, palette.primary);
          if (showingStatus) {
            expect(palette.primary, const Color(0xFF467F7E));
          }
          expect(
            tester.widget<Text>(find.text(selected)).style?.color,
            palette.onPrimary,
          );
          expect(
            materialFor(secondary).color,
            palette.textMuted.withValues(alpha: 0.12),
          );
          expect(
            tester.widget<Text>(find.text(secondary)).style?.color,
            palette.text,
          );
          // Each label reads against what is really behind it: the button
          // fill composited over the bar surface.
          for (final (label, foreground) in [
            (selected, palette.onPrimary),
            (secondary, palette.text),
          ]) {
            final fill = materialFor(label).color ?? surface.color;
            final background = Color.alphaBlend(fill, surface.color);
            expect(
              _contrast(foreground, background),
              greaterThanOrEqualTo(4.5),
              reason: '$label on $themeType, showingStatus $showingStatus',
            );
          }
          // No surface, hairline or shadow around the bar.
          expect(
            find.descendant(
              of: find.byType(BullPaymentViews),
              matching: find.byType(PhysicalModel),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byType(BullPaymentViews),
              matching: find.byType(Divider),
            ),
            findsNothing,
          );
          final nextSelector = tester.getRect(switchFinder);
          final nextScene = tester.getRect(find.byKey(const ValueKey('scene')));
          if (selectorRect != null) {
            expect(nextSelector, selectorRect);
            expect(nextScene, sceneRect);
          }
          selectorRect = nextSelector;
          sceneRect = nextScene;
        }
      });
    }

    Widget views({required bool showingStatus, bool withSwitch = true}) =>
        wrapWithTheme(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(400, 800),
              padding: EdgeInsets.only(bottom: 30),
            ),
            child: BullPaymentViews(
              showingStatus: showingStatus,
              switcher: withSwitch
                  ? BullPaymentViewSwitch(
                      showingStatus: showingStatus,
                      statusLabel: 'Status',
                      detailsLabel: 'Details',
                      semanticsLabel: 'Views',
                      onStatus: () {},
                      onDetails: () {},
                    )
                  : null,
              views: Builder(
                builder: (context) => Text(
                  'inset ${MediaQuery.paddingOf(context).bottom}',
                  key: ValueKey(showingStatus),
                ),
              ),
            ),
          ),
        );

    testWidgets('the switch stays in place across views', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(views(showingStatus: true));
      final onStatus = tester.getRect(find.byType(BullPaymentViewSwitch));
      await tester.pumpWidget(views(showingStatus: false));
      final onDetails = tester.getRect(find.byType(BullPaymentViewSwitch));
      expect(onDetails, onStatus);
      // Centred, above the bottom inset.
      expect(onStatus.center.dx, closeTo(400 / 2, .5));
      expect(onStatus.bottom, lessThanOrEqualTo(800 - 30));
    });

    testWidgets('the bar surface reaches the screen edge, buttons stop above '
        'the inset and are at least 48 dp', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(views(showingStatus: true));
      final surface = find.ancestor(
        of: find.byType(BullPaymentViewSwitch),
        matching: find.byType(ColoredBox),
      );
      expect(tester.getRect(surface.first).bottom, 800);
      final buttons = find.byType(BullToolButton);
      expect(tester.getRect(buttons.first).bottom, lessThanOrEqualTo(800 - 30));
      final a = tester.getRect(buttons.at(0));
      final b = tester.getRect(buttons.at(1));
      expect(a.width, b.width);
      for (final r in [a, b]) {
        expect(r.width, greaterThanOrEqualTo(48));
        expect(r.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('BullActionBar equal buttons, selection and disabled state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final taps = <String>[];
      await tester.pumpWidget(
        wrapWithTheme(
          BullActionBar(
            onScene: true,
            items: [
              BullActionBarItem(
                label: 'New route',
                icon: BullIcons.history,
                disabled: true,
                onPressed: () => taps.add('route'),
              ),
              BullActionBarItem(
                label: 'Snowflake',
                icon: BullIcons.showChart,
                selected: true,
                onPressed: () => taps.add('snow'),
              ),
              BullActionBarItem(
                label: 'Vault key',
                icon: BullIcons.receiptLong,
                onPressed: () => taps.add('key'),
              ),
            ],
          ),
        ),
      );
      final widths = [
        for (final r in find.byType(BullToolButton).evaluate())
          tester.getSize(find.byWidget(r.widget)).width,
      ];
      expect(widths.toSet(), hasLength(1));
      await tester.tap(find.text('New route'), warnIfMissed: false);
      await tester.tap(find.text('Snowflake'));
      expect(taps, ['snow']);
      expect(
        tester.getSemantics(find.text('Snowflake')),
        matchesSemantics(
          label: 'Snowflake',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
          hasEnabledState: true,
          isEnabled: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('the strip takes the bottom inset, not the views', (
      tester,
    ) async {
      await tester.pumpWidget(views(showingStatus: true));
      expect(find.text('inset 0.0'), findsOneWidget);

      await tester.pumpWidget(views(showingStatus: true, withSwitch: false));
      expect(find.text('inset 30.0'), findsOneWidget);
      expect(find.byType(BullPaymentViewSwitch), findsNothing);
    });
  });
}
