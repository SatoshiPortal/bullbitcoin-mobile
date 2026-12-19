import 'dart:async';

import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullListRow, BullShortcut, BullShortcutBar;
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'shortcuts_test.dart' show MemoryStorage;

const defaults = [
  Shortcut.support,
  Shortcut.priceHistory,
  Shortcut.transfer,
  Shortcut.toggleAmounts,
];
const available = {...defaults, Shortcut.map};

class DelayedStorage extends MemoryStorage {
  final ready = Completer<String?>();
  @override
  Future<String?> read(String key) => ready.future;
}

Future<void> mount(
  WidgetTester tester,
  ShortcutsCubit facade, {
  VoidCallback? onCustomize,
}) => tester.pumpWidget(
  MaterialApp(
    theme: ThemeData(extensions: testBullExtensions),
    localizationsDelegates: const [
      ShortcutsFallbackDelegate(),
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13),
        child: ShortcutsRow(
          cubit: facade,
          onAction: (_) {},
          onCustomize: onCustomize ?? () {},
        ),
      ),
    ),
  ),
);

void main() {
  matrixTests();
  testWidgets('all cell widths match, including More, and long press edits', (
    tester,
  ) async {
    var edits = 0;
    final facade = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );
    await mount(tester, facade, onCustomize: () => edits++);
    await tester.pumpAndSettle();
    expect(find.byType(WalletShortcutsCard), findsOneWidget);
    final buttons = find.byType(BullShortcut);
    expect(buttons, findsNWidgets(4));
    final width = tester.getSize(buttons.first).width;
    for (var i = 1; i < 4; i++) {
      expect(tester.getSize(buttons.at(i)).width, closeTo(width, .01));
    }
    await tester.longPress(buttons.first);
    await tester.pumpAndSettle();
    expect(edits, 1);
    await tester.longPress(buttons.last);
    await tester.pumpAndSettle();
    expect(edits, 2);
  });

  testWidgets('loading reserves exactly the loaded row height', (tester) async {
    final storage = DelayedStorage();
    final facade = createShortcutsCubit(
      storage: storage,
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );
    await mount(tester, facade);
    final before = tester.getSize(find.byType(ShortcutsRow));
    expect(
      before.height,
      BullShortcutBar.heightOf(tester.element(find.byType(ShortcutsRow))),
    );
    expect(
      tester.widget<BullShortcut>(find.byType(BullShortcut).first).disabled,
      isTrue,
    );
    storage.ready.complete(null);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ShortcutsRow)), before);
    expect(
      tester.widget<BullShortcut>(find.byType(BullShortcut).first).disabled,
      isFalse,
    );
  });

  testWidgets('More lists each shortcut with what it does, Edit closes it', (
    tester,
  ) async {
    var edits = 0;
    final facade = createShortcutsCubit(
      storage: MemoryStorage(),
      warning: (_) {},
      exchangeVisible: Stream.value(true),
    );
    await mount(tester, facade, onCustomize: () => edits++);
    await tester.pumpAndSettle();
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.byType(WalletShortcutsMoreSheet), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    // Prototype `h-more`: full names in rows, a caption where it helps.
    expect(find.text('Show amounts'), findsOneWidget);
    expect(find.text('Map'), findsOneWidget);
    expect(find.text('Exchange'), findsOneWidget);
    expect(find.text('Balance, orders, recurring buy'), findsOneWidget);
    expect(find.byType(BullListRow), findsWidgets);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(edits, 1);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('More'), findsOneWidget);
  });
}

// The full row keeps the wallet's real 13 dp margins at narrow widths.
void matrixTests() {
  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final locale in [const Locale('en'), const Locale('fr')]) {
        testWidgets(
          'row $width dp ${locale.languageCode} ${scale}x keeps labels accessible',
          (tester) async {
            tester.view.physicalSize = Size(width, 800);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.resetPhysicalSize);
            addTearDown(tester.view.resetDevicePixelRatio);
            final semantics = tester.ensureSemantics();
            try {
              final facade = createShortcutsCubit(
                storage: MemoryStorage(),
                warning: (_) {},
                exchangeVisible: Stream.value(true),
              );
              await tester.pumpWidget(
                MaterialApp(
                  locale: locale,
                  supportedLocales: const [Locale('en'), Locale('fr')],
                  theme: ThemeData(extensions: testBullExtensions),
                  localizationsDelegates: const [
                    ShortcutsFallbackDelegate(),
                    ...GlobalMaterialLocalizations.delegates,
                  ],
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child ?? const SizedBox.shrink(),
                  ),
                  home: Scaffold(
                    body: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: ShortcutsRow(
                        cubit: facade,
                        onAction: (_) {},
                        onCustomize: () {},
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              final cells = find.byType(BullShortcut);
              expect(cells, findsNWidgets(4));
              final first = tester.getRect(cells.first);
              for (var i = 0; i < 4; i++) {
                final rect = tester.getRect(cells.at(i));
                expect(rect.width, closeTo(first.width, .01));
                expect(rect.top, first.top);
                expect(rect.left, greaterThanOrEqualTo(13));
                expect(rect.right, lessThanOrEqualTo(width - 13));
                final cell = tester.widget<BullShortcut>(cells.at(i));
                expect(
                  find.bySemanticsLabel(cell.semanticLabel ?? cell.label),
                  findsOneWidget,
                );
              }
            } finally {
              semantics.dispose();
            }
          },
        );
      }
    }
  }
}
