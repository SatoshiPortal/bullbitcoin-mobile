import 'dart:ui' show Tristate;

import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:fees/fees.dart';
import 'package:fees_feature/fees_feature.dart';
import 'package:fees_pages/fees_pages.dart' show FeesLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

// BullTopBar renders its title in uppercase.
Finder _barTitle(String text) => find.text(text.toUpperCase());

void main() {
  testWidgets('opens the mounted route and selects the saved fee source', (
    tester,
  ) async {
    final fees = _Fees();
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_settings(fees));
      expect(fees.reads, 0);

      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();

      expect(_barTitle('Fee estimates source'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Mempool')).dy,
        lessThan(tester.getTopLeft(find.text('Electrum')).dy),
      );
      expect(
        find.text(
          'Live fee rates from your Mempool server (Wallet › Servers).',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Fee estimate from your Electrum server.'),
        findsOneWidget,
      );
      expect(_selected(tester, 'Electrum'), Tristate.isTrue);

      await tester.tap(find.text('Mempool'));
      await tester.pumpAndSettle();

      expect(fees.source, FeeSource.mempool);
      expect(_selected(tester, 'Mempool'), Tristate.isTrue);
      expect(find.text('Default'), findsNothing);
      expect(
        find.textContaining('Regtest always uses Electrum.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Electrum'));
      await tester.pumpAndSettle();
      expect(fees.source, FeeSource.electrum);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('keeps the current selection and retries a failed save', (
    tester,
  ) async {
    final fees = _Fees(failWrite: true);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_settings(fees));
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mempool'));
      await tester.pumpAndSettle();

      expect(fees.source, FeeSource.electrum);
      expect(_selected(tester, 'Electrum'), Tristate.isTrue);
      expect(find.textContaining('Could not save'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(fees.source, FeeSource.mempool);
      expect(_selected(tester, 'Mempool'), Tristate.isTrue);
      expect(find.textContaining('Could not save'), findsNothing);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('exposes a retry if loading the fee source fails', (
    tester,
  ) async {
    final fees = _Fees(failRead: true);
    await tester.pumpWidget(_settings(fees));
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();

    expect(find.text('Could not load the fee source.'), findsOneWidget);
    expect(find.text('Electrum'), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Electrum'), findsOneWidget);
    expect(find.text('Could not load the fee source.'), findsNothing);
  });

  test('localizes the settings entry using the language and fallback', () {
    expect(
      FeesNavigation.settingsTitle('fr_CA'),
      'Source des estimations de frais',
    );
    expect(
      FeesNavigation.settingsTitle('es-MX'),
      'Fuente de estimación de comisiones',
    );
    expect(FeesNavigation.settingsTitle('de'), 'Quelle der Gebührenschätzung');
  });

  test(
    'the wallet label reads the network-aware selection without a default',
    () async {
      final fees = _Fees();
      final feature = FeesFeature.mount(
        fees: () => fees,
        readBitcoinNetwork: () async => const Ok(BitcoinNetwork.testnet),
      );
      expect(await feature.selectedSourceLabel('en'), 'Electrum');
      await fees.saveSource(FeeSource.mempool);
      expect(await feature.selectedSourceLabel('en'), 'Mempool');
      expect(fees.lastNetwork, BitcoinNetwork.testnet);
      fees.failRead = true;
      expect(await feature.selectedSourceLabel('en'), isNull);
    },
  );

  for (final (locale, retryLabel) in const [
    (Locale('de'), 'Erneut versuchen'),
    (
      Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
      'Dobara Try Karo',
    ),
  ]) {
    testWidgets('offers a localized retry for $locale', (tester) async {
      final fees = _Fees(failRead: true);
      await tester.pumpWidget(_settings(fees, locale: locale));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();

      expect(find.text(retryLabel), findsOneWidget);
      await tester.tap(find.text(retryLabel));
      await tester.pumpAndSettle();

      expect(find.text('Electrum'), findsOneWidget);
    });
  }
}

Tristate _selected(WidgetTester tester, String label) => tester
    .getSemantics(find.bySemanticsLabel(label))
    .flagsCollection
    .isSelected;

Widget _settings(Fees fees, {Locale locale = const Locale('en')}) {
  final feature = FeesFeature.mount(
    fees: () => fees,
    readBitcoinNetwork: () async => const Ok(BitcoinNetwork.mainnet),
  );
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => FeesNavigation.openSettings(context),
            child: const Text('Open settings'),
          ),
        ),
      ),
      ...feature.routes,
    ],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(
    theme: ThemeData(extensions: testBullExtensions),
    locale: locale,
    supportedLocales: [locale],
    localizationsDelegates: const [
      FeesLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    routerConfig: router,
  );
}

class _Fees implements Fees {
  FeeSource source = FeeSource.electrum;
  bool failRead;
  bool failWrite;
  int reads = 0;
  BitcoinNetwork? lastNetwork;

  _Fees({this.failRead = false, this.failWrite = false});

  @override
  Future<Result<FeeSource, FeesFailure>> readSource({
    required BitcoinNetwork network,
  }) async {
    reads++;
    lastNetwork = network;
    if (failRead) {
      failRead = false;
      return const Err(FeeSourceReadFailure());
    }
    return Ok(source);
  }

  @override
  Future<Result<({FeeSource selected, FeeSource defaultSource}), FeesFailure>>
  readSourceSettings({required BitcoinNetwork network}) async =>
      (await readSource(
        network: network,
      )).map((source) => (selected: source, defaultSource: FeeSource.mempool));

  @override
  Future<Result<void, FeesFailure>> saveSource(FeeSource source) async {
    if (failWrite) {
      failWrite = false;
      return const Err(FeeSourceWriteFailure());
    }
    this.source = source;
    return const Ok(null);
  }

  @override
  Future<Result<FeeOptions, FeesFailure>> estimate(
    Network network, {
    FeeSource? source,
  }) => throw StateError('Unexpected estimate');
}
