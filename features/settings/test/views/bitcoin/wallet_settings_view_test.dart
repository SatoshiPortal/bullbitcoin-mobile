import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:settings/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullGlyph, BullGlyphShape, BullListRow;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSettingsCubit extends Mock implements SettingsCubit {}

SettingsState _settingsState({
  bool isSuperuser = true,
  bool isDevModeEnabled = true,
  bool isSpWalletSetup = false,
}) => SettingsState(
  storedSettings: SettingsEntity(
    environment: Environment.mainnet,
    bitcoinUnit: BitcoinUnit.sats,
    currencyCode: 'USD',
    isSuperuser: isSuperuser,
    isDevModeEnabled: isDevModeEnabled,
  ),
  isSpWalletSetup: isSpWalletSetup,
);

Widget _buildPage({
  required SettingsCubit settingsCubit,
  required bool dangerZone,
  Future<String?> Function(String)? readFeeSourceLabel,
}) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  localizationsDelegates: settingsTestLocalizationsDelegates,
  supportedLocales: SettingsLocalizations.supportedLocales,
  home: BlocProvider<SettingsCubit>.value(
    value: settingsCubit,
    child: dangerZone
        ? const DangerZoneView()
        : WalletSettingsView(readFeeSourceLabel: readFeeSourceLabel),
  ),
);

void main() {
  late _MockSettingsCubit settingsCubit;

  setUp(() {
    settingsCubit = _MockSettingsCubit();
    when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => settingsCubit.checkSpWalletSetup()).thenAnswer((_) async {});
  });

  // Product tests in test/features/settings/experimental_switches_test.dart
  // exercise presence with the persisted Silent availability capability.
  Future<void> pumpScreen(
    WidgetTester tester, {
    required bool isSuperuser,
    required bool isDevModeEnabled,
    required bool isSpWalletSetup,
    bool dangerZone = false,
    Future<String?> Function(String)? readFeeSourceLabel,
  }) async {
    when(() => settingsCubit.state).thenReturn(
      _settingsState(
        isSuperuser: isSuperuser,
        isDevModeEnabled: isDevModeEnabled,
        isSpWalletSetup: isSpWalletSetup,
      ),
    );
    await tester.pumpWidget(
      _buildPage(
        settingsCubit: settingsCubit,
        dangerZone: dangerZone,
        readFeeSourceLabel: readFeeSourceLabel,
      ),
    );
  }

  testWidgets('matches the core wallet row order in the atlas', (tester) async {
    await pumpScreen(
      tester,
      isSuperuser: false,
      isDevModeEnabled: false,
      isSpWalletSetup: false,
    );
    final labels = [
      'Add a wallet',
      'Broadcast a transaction',
      'Fee estimates',
      'Payjoin',
      'Swaps',
      'Electrum servers',
      'Mempool server',
    ];
    // Mainnet hides Ark, and Swaps owns the Auto swap and recovery entries.
    expect(find.text('Ark'), findsNothing);
    expect(find.text('Auto Swap'), findsNothing);
    expect(find.text('SWAPS'), findsNothing);
    expect(find.text('Swap Restore'), findsNothing);
    expect(find.text('Auto swap, routing, recovery'), findsNothing);
    final positions = [
      for (final label in labels) tester.getTopLeft(find.text(label)).dy,
    ];
    expect(positions, orderedEquals([...positions]..sort()));
  });

  testWidgets(
    'keeps the last fee value until a same-context refresh completes',
    (tester) async {
      final next = Completer<String?>();
      var reads = 0;
      when(() => settingsCubit.state).thenReturn(_settingsState());
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => BlocProvider<SettingsCubit>.value(
              value: settingsCubit,
              child: WalletSettingsView(
                readFeeSourceLabel: (_) =>
                    ++reads == 1 ? Future.value('Mempool') : next.future,
              ),
            ),
          ),
          GoRoute(
            path: '/fee',
            name: 'bitcoinFeeSource',
            builder: (_, _) => const SizedBox(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: settingsTestLocalizationsDelegates,
          supportedLocales: SettingsLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mempool'), findsOneWidget);
      await tester.tap(find.text('Fee estimates'));
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('Mempool'), findsOneWidget);
      next.complete('Electrum');
      await tester.pumpAndSettle();
      expect(find.text('Mempool'), findsNothing);
      expect(find.text('Electrum'), findsOneWidget);
    },
  );

  group('Lightning address row', () {
    Future<GoRouter> open(
      WidgetTester tester,
      Future<({String? address})?> Function()? read,
    ) async {
      when(() => settingsCubit.state).thenReturn(_settingsState());
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => BlocProvider<SettingsCubit>.value(
              value: settingsCubit,
              child: WalletSettingsView(readLightningAddress: read),
            ),
          ),
          GoRoute(
            path: '/ark/lightning-address',
            builder: (_, _) => const Text('the Lightning address page'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: settingsTestLocalizationsDelegates,
          supportedLocales: SettingsLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('is absent without a reader, and when the reader has no row '
        'to show', (tester) async {
      for (final read in [null, () async => null]) {
        await open(tester, read);
        expect(find.textContaining('Lightning address'), findsNothing);
        expect(find.text('Swaps'), findsOneWidget);
      }
    });

    testWidgets('offers the set-up after Swaps, then opens the address', (
      tester,
    ) async {
      String? address;
      final router = await open(tester, () async => (address: address));
      expect(find.text('Set up a Lightning address'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Set up a Lightning address')).dy,
        greaterThan(tester.getTopLeft(find.text('Swaps')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Set up a Lightning address')).dy,
        lessThan(tester.getTopLeft(find.text('Electrum servers')).dy),
      );

      await tester.tap(find.text('Set up a Lightning address'));
      await tester.pumpAndSettle();
      expect(find.text('the Lightning address page'), findsOneWidget);

      // Read again on the way back: the row no longer offers the set-up.
      address = 'alice@pay.example.com';
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('Set up a Lightning address'), findsNothing);
      expect(find.text('Lightning address'), findsOneWidget);
      // The address itself is on its page only.
      expect(find.textContaining('alice@'), findsNothing);
    });
  });

  for (final label in ['Mempool', 'Electrum', null]) {
    testWidgets('Wallet displays the effective fee value: $label', (
      tester,
    ) async {
      final locales = <String>[];
      await pumpScreen(
        tester,
        isSuperuser: false,
        isDevModeEnabled: false,
        isSpWalletSetup: false,
        readFeeSourceLabel: (locale) async {
          locales.add(locale);
          return label;
        },
      );
      await tester.pumpAndSettle();
      expect(locales, ['en']);
      final title = find.text('Fee estimates');
      final row = find.ancestor(of: title, matching: find.byType(BullListRow));
      final actual = tester.widget<BullListRow>(row);
      expect(actual.subtitle, isNull);
      if (label == null) {
        expect(actual.trailing, isNull);
        return;
      }
      final value = find.descendant(of: row, matching: find.text(label));
      final chevron = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is BullGlyph &&
              widget.shape == BullGlyphShape.chevronRight,
        ),
      );
      expect(
        tester.getTopLeft(value).dx,
        greaterThan(tester.getTopRight(title).dx),
      );
      expect(
        tester.getTopRight(value).dx,
        lessThan(tester.getTopLeft(chevron).dx),
      );
    });
  }

  group('superuser + dev mode both on', () {
    testWidgets('Wallet no longer renders Silent Payments', (tester) async {
      await pumpScreen(
        tester,
        isSuperuser: true,
        isDevModeEnabled: true,
        isSpWalletSetup: false,
      );
      expect(find.text('Silent Payments'), findsNothing);
      verifyNever(settingsCubit.checkSpWalletSetup);
    });

    testWidgets('refreshes the SP setup flag on entry', (tester) async {
      await pumpScreen(
        tester,
        isSuperuser: true,
        isDevModeEnabled: true,
        isSpWalletSetup: false,
        dangerZone: true,
      );

      verify(() => settingsCubit.checkSpWalletSetup()).called(1);
    });
  });

  group('gate off hides Silent Payments regardless of setup', () {
    for (final isSpWalletSetup in [false, true]) {
      testWidgets('superuser off (setup=$isSpWalletSetup)', (tester) async {
        await pumpScreen(
          tester,
          isSuperuser: false,
          isDevModeEnabled: true,
          isSpWalletSetup: isSpWalletSetup,
          dangerZone: true,
        );

        expect(find.text('Silent Payments'), findsNothing);
      });

      testWidgets('dev mode off (setup=$isSpWalletSetup)', (tester) async {
        await pumpScreen(
          tester,
          isSuperuser: true,
          isDevModeEnabled: false,
          isSpWalletSetup: isSpWalletSetup,
          dangerZone: true,
        );

        expect(find.text('Silent Payments'), findsNothing);
      });
    }
  });
}
