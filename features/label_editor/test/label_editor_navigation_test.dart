import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:label_editor/label_editor.dart';
import 'package:label_editor/setup.dart';
import 'package:labels/labels.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Labels extends Mock implements Labels {}

void main() {
  testWidgets(
    'a short suggestion is a named 48 dp target that fills the field',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => LabelEditor.label(
                  context,
                  title: 'Transaction note',
                  suggestionsFuture: Future.value({'A', 'Rent'}),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            LabelEditorLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: LabelEditorLocalizations.supportedLocales,
          routerConfig: router,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final suggestion = find.bySemanticsLabel('A');
      expect(suggestion, findsOneWidget);
      final size = tester.getSize(suggestion);
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
      await tester.tap(suggestion);
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'A',
      );
      semantics.dispose();
    },
  );

  testWidgets('the shared annotation field keeps its name while editing', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const title = 'Transaction note';
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => LabelEditor.label(context, title: title),
              child: const Text('Open'),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          LabelEditorLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: LabelEditorLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    final editor = find.byType(EditableText);
    for (final value in ['', 'Payment received']) {
      if (value.isNotEmpty) {
        await tester.enterText(editor, value);
        await tester.pump();
      }
      final data = tester.getSemantics(editor).getSemanticsData();
      expect(data.label, title);
      expect(data.value, value);
      expect(data.flagsCollection.isTextField, isTrue);
    }
    semantics.dispose();
  });

  for (final allowEmpty in [false, true]) {
    testWidgets('an optional label can be cleared: $allowEmpty', (
      tester,
    ) async {
      String? saved = 'untouched';
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () async => saved = await LabelEditor.label(
                  context,
                  title: 'Note',
                  initialValue: 'Accidental note',
                  allowEmpty: allowEmpty,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            LabelEditorLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: LabelEditorLocalizations.supportedLocales,
          routerConfig: router,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '');
      await tester.pump();

      final save = tester.widget<BullButton>(find.byType(BullButton));
      expect(save.disabled, !allowEmpty);
      if (allowEmpty) {
        await tester.tap(find.byType(BullButton));
        await tester.pumpAndSettle();
        expect(saved, '');
      }
    });
  }

  testWidgets('opens the mounted labels route and resolves labels lazily', (
    tester,
  ) async {
    var lookups = 0;
    final labels = _Labels();
    final editor = LabelEditorFeature.mount(
      labels: () {
        lookups++;
        return labels;
      },
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () => LabelEditor.open(context),
              child: const Text('Open'),
            ),
          ),
        ),
        ...editor.routes,
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          LabelEditorLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: LabelEditorLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    expect(lookups, 0);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(router.namedLocation('labels'), '/labels');
    expect(
      find.text('Import or export wallet labels using the BIP329 standard'),
      findsOneWidget,
    );
    expect(find.text('Import labels'), findsOneWidget);
    expect(find.text('Export labels'), findsOneWidget);
    expect(lookups, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a suggestion fills the note and Save returns it', (
    tester,
  ) async {
    String? saved;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () async => saved = await LabelEditor.label(
                context,
                title: 'Transaction note',
                suggestionsFuture: Future.value({'Rent', 'Groceries'}),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          LabelEditorLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: LabelEditorLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    // The title leads the sheet and the field opens focused.
    expect(find.text('Transaction note'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await tester.tap(find.bySemanticsLabel('Rent'));
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Rent',
    );

    await tester.tap(find.byType(BullButton));
    await tester.pumpAndSettle();
    expect(saved, 'Rent');
  });
}
