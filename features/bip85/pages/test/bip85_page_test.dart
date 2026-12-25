import 'package:bip85_pages/bip85_pages.dart'
    show Bip85Localizations, Bip85Page;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          Bip85Localizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        theme: ThemeData(extensions: testBullExtensions),
        home: page,
      ),
    );
  }

  testWidgets(
    'loading with no derivations shows shimmer skeleton and progress',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await pump(
          tester,
          Bip85Page(
            onBack: () {},
            onDeriveMnemonic: null,
            onDeriveHex: null,
            loading: true,
            derivationCount: 0,
            derivationBuilder: (_, _) => throw StateError('must not be called'),
          ),
        );
        await tester.pump();

        final progress = tester.widget<BullFadingLinearProgress>(
          find.byType(BullFadingLinearProgress),
        );
        expect(progress.trigger, isTrue);
        expect(find.byType(BullListGroup), findsOneWidget);
        expect(find.byType(BullShimmerLine), findsWidgets);
        expect(
          tester.getSemantics(find.bySemanticsLabel('Loading')),
          matchesSemantics(label: 'Loading', isLiveRegion: true),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('renders derivations inside BullListGroup', (tester) async {
    await pump(
      tester,
      Bip85Page(
        onBack: () {},
        onDeriveMnemonic: () {},
        onDeriveHex: () {},
        loading: false,
        derivationCount: 2,
        derivationBuilder: (_, index) => BullListRow(title: 'Child $index'),
      ),
    );

    final progress = tester.widget<BullFadingLinearProgress>(
      find.byType(BullFadingLinearProgress),
    );
    expect(progress.trigger, isFalse);
    expect(find.byType(BullListGroup), findsOneWidget);
    expect(find.byType(BullShimmerLine), findsNothing);
    expect(find.text('Child 0'), findsOneWidget);
    expect(find.text('Child 1'), findsOneWidget);
  });

  testWidgets('loading with existing derivations keeps rows visible', (
    tester,
  ) async {
    await pump(
      tester,
      Bip85Page(
        onBack: () {},
        onDeriveMnemonic: () {},
        onDeriveHex: () {},
        loading: true,
        derivationCount: 1,
        derivationBuilder: (_, index) => BullListRow(title: 'Child $index'),
      ),
    );
    await tester.pump();

    expect(find.byType(BullShimmerLine), findsNothing);
    expect(find.text('Child 0'), findsOneWidget);
    final progress = tester.widget<BullFadingLinearProgress>(
      find.byType(BullFadingLinearProgress),
    );
    expect(progress.trigger, isTrue);
  });
}
