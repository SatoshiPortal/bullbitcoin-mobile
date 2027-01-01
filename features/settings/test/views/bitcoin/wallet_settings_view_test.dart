import 'package:ark/ark.dart' show ArkAccountId;
import 'package:ark_pages/ark_pages.dart' show ArkLocalizations;
import 'package:bull_ark/ark_ui.dart'
    show ArkLightningChoice, ArkLightningWallet;

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart'
    show BitcoinNetwork, BitcoinUnit, Fingerprint;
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

  testWidgets(
    'the Default Lightning wallet row shows the pick and changes it',
    (tester) async {
      when(() => settingsCubit.state).thenReturn(_settingsState());
      final account = ArkAccountId(
        parent: Fingerprint('00112233'),
        network: BitcoinNetwork.regtest,
        serverIdentity: 'https://ark.example',
      );
      ArkLightningWallet? picked;
      Future<void> open({required bool ark}) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: [
              ...settingsTestLocalizationsDelegates,
              ArkLocalizations.delegate,
            ],
            supportedLocales: SettingsLocalizations.supportedLocales,
            home: BlocProvider<SettingsCubit>.value(
              value: settingsCubit,
              child: WalletSettingsView(
                readLightningChoice: () async => ark
                    ? ArkLightningChoice(
                        account,
                        picked,
                        save: (wallet) async => picked = wallet,
                      )
                    : null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open(ark: false);
      expect(find.text('Default Lightning wallet'), findsNothing);

      await open(ark: true);
      expect(find.text('Ark'), findsNothing);
      expect(find.text('Liquid'), findsNothing);
      for (final (name, wallet) in [
        ('Ark', ArkLightningWallet.ark),
        ('Liquid', ArkLightningWallet.liquid),
      ]) {
        await tester.tap(find.text('Default Lightning wallet'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(name).last);
        await tester.pumpAndSettle();
        expect(picked, wallet);
        expect(find.text(name), findsOneWidget);
      }
    },
  );

  group('Lightning address row', () {
    Future<void> open(
      WidgetTester tester,
      Future<bool> Function()? offers,
    ) async {
      when(() => settingsCubit.state).thenReturn(_settingsState());
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => BlocProvider<SettingsCubit>.value(
              value: settingsCubit,
              child: WalletSettingsView(offersLightningAddress: offers),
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
    }

    testWidgets('is absent unless it is offered', (tester) async {
      for (final offers in [null, () async => false]) {
        await open(tester, offers);
        expect(find.textContaining('Lightning address'), findsNothing);
        expect(find.text('Swaps'), findsOneWidget);
      }
    });

    testWidgets('follows Swaps and opens the address page', (tester) async {
      await open(tester, () async => true);
      final row = find.text('Lightning address');
      final top = tester.getTopLeft(row).dy;
      expect(top, greaterThan(tester.getTopLeft(find.text('Swaps')).dy));
      expect(
        top,
        lessThan(tester.getTopLeft(find.text('Electrum servers')).dy),
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('the Lightning address page'), findsOneWidget);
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
