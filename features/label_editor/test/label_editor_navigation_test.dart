import 'package:bull_ui/bull_ui.dart'
    show BullInputText, bullUiLocalizationsDelegates;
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
  testWidgets('a new label is named inside the box above the editor', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          LabelEditorLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: LabelEditorLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => LabelEditor.manage(
                context,
                labels: [],
                onAdd: (_) async => true,
                onRemove: (_) async => true,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byType(BullInputText));
    final label = tester.getRect(find.text('NEW LABEL'));
    final value = find.byType(EditableText);
    expect(field.contains(label.center), isTrue);
    expect(label.bottom, lessThan(tester.getTopLeft(value).dy));
    await tester.enterText(value, 'Travel');
    await tester.pump();
    expect(find.text('NEW LABEL'), findsOneWidget);
  });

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
        localizationsDelegates: [
          LabelEditorLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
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
}
