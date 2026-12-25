import 'dart:async';
import 'dart:io';

import 'package:bitcoin_price/testing.dart';
import 'package:preferences/preferences.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullGlyph,
        BullGlyphShape,
        BullListRow,
        BullPickerSheet,
        BullSegmented,
        PickerChoice,
        SettingsExperimentalFeatureRow,
        SettingsListRow,
        SettingsSegmentedRow,
        SettingsSwitchControl,
        bullUiLocalizationsDelegate;
import 'package:primitives/primitives.dart' show BitcoinUnit, Ok;
import 'package:bull_ui/app_theme.dart';
import 'package:settings/settings.dart' show TranslationWarningBottomSheet;
import 'package:settings/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSettingsCubit extends Mock implements SettingsCubit {}

SettingsState _settingsState({
  bool revokeSpFailed = false,
  bool superuser = true,
  bool devMode = true,
  Environment environment = Environment.mainnet,
}) => SettingsState(
  storedSettings: SettingsEntity(
    environment: environment,
    bitcoinUnit: BitcoinUnit.sats,
    currencyCode: 'USD',
    isSuperuser: superuser,
    isDevModeEnabled: devMode,
  ),
  revokeSpFailed: revokeSpFailed,
);

Widget _buildPage({
  required SettingsCubit settingsCubit,
  List<WidgetBuilder> switches = const [],
  bool dangerZone = false,
}) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  localizationsDelegates: const [
    bullUiLocalizationsDelegate,
    ...settingsTestLocalizationsDelegates,
  ],
  supportedLocales: SettingsLocalizations.supportedLocales,
  // The translation warning sizes itself off Device.screen, which main() seeds at
  // startup; do the same here rather than stubbing the picker out.
  home: Builder(
    builder: (context) {
      Device.init(context);

      return MultiBlocProvider(
        providers: [
          BlocProvider<SettingsCubit>.value(value: settingsCubit),
          BitcoinPriceFixture.prices(availableCurrencies: const ['USD', 'CAD']),
        ],
        child: DeveloperSwitchesScope(
          switches: switches,
          child: dangerZone ? const DangerZoneView() : const AppSettingsView(),
        ),
      );
    },
  ),
);

void main() {
  late _MockSettingsCubit settingsCubit;

  setUpAll(() async {
    registerFallbackValue(AppThemeMode.system);
    registerFallbackValue(Language.unitedStatesEnglish);
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      'Golos Text',
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
  });

  // The revoke leaves the wallet unloadable but still on disk, and only the
  // user can retry it, so the failure has to reach the screen.
  const failureMessage =
      'Could not fully delete the Silent Payments wallet. It is disabled and '
      'cannot be reloaded. Turn developer mode off again to retry.';

  setUp(() {
    settingsCubit = _MockSettingsCubit();
    when(() => settingsCubit.state).thenReturn(_settingsState());
    when(settingsCubit.checkSpWalletSetup).thenAnswer((_) async {});
  });

  // Tall enough that the settings list lays out without overflowing.
  Future<void> pumpScreen(
    WidgetTester tester, {
    bool dangerZone = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _buildPage(settingsCubit: settingsCubit, dangerZone: dangerZone),
    );
  }

  testWidgets('a failed silent payments revoke is surfaced', (tester) async {
    when(() => settingsCubit.stream)
        .thenAnswer((_) => Stream.value(_settingsState(revokeSpFailed: true)));

    await pumpScreen(tester, dangerZone: true);
    when(() => settingsCubit.state)
        .thenReturn(_settingsState(revokeSpFailed: true));
    await tester.pump();
    await tester.pump();

    expect(find.text(failureMessage), findsOneWidget);

    // Drain the snackbar's own display timer so it does not outlive the test.
    await tester.pump(const Duration(seconds: 4));
  });

  for (final (superuser, devMode, shown) in [
    (true, true, true),
    (true, false, false),
    (false, true, false),
    (false, false, false),
  ]) {
    testWidgets('developer switches of other features are '
        '${shown ? 'offered' : 'hidden'} with superuser=$superuser '
        'and dev mode=$devMode', (tester) async {
      when(() => settingsCubit.state)
          .thenReturn(_settingsState(superuser: superuser, devMode: devMode));
      when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _buildPage(
          settingsCubit: settingsCubit,
          dangerZone: true,
          switches: [(_) => const Text('Owned switch')],
        ),
      );
      await tester.pump();

      expect(find.text('Owned switch'), shown ? findsOneWidget : findsNothing);
    });
  }

  testWidgets('the dark mode switch stores an explicit theme', (tester) async {
    when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => settingsCubit.changeThemeMode(any())).thenAnswer((_) async {});

    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Dark Mode'), findsOneWidget);
    final darkMode = find.ancestor(
      of: find.text('Dark Mode'),
      matching: find.byType(BullListRow),
    );
    final toggle = find.descendant(of: darkMode, matching: find.byType(Switch));
    // The page runs the light theme, so the switch reads off.
    expect(tester.widget<Switch>(toggle).value, isFalse);

    await tester.tap(toggle);
    verify(() => settingsCubit.changeThemeMode(AppThemeMode.dark)).called(1);
  });

  testWidgets('the payment animations switch is on by default and toggles', (
    tester,
  ) async {
    when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => settingsCubit.toggleShowPaymentAnimations(any()))
        .thenAnswer((_) async {});

    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Payment animations'), findsOneWidget);
    expect(
      find.text('When off, payments open their details directly.'),
      findsNothing,
    );
    final tile = find.ancestor(
      of: find.text('Payment animations'),
      matching: find.byType(BullListRow),
    );
    final toggle = find.descendant(of: tile, matching: find.byType(Switch));
    for (final row in tester.widgetList<BullListRow>(
      find.byType(BullListRow),
    )) {
      expect(row.subtitle, isNull, reason: row.title);
    }
    expect(tester.widget<Switch>(toggle).value, isTrue);

    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    verify(() => settingsCubit.toggleShowPaymentAnimations(false)).called(1);
  });

  testWidgets('a clean dev mode toggle says nothing', (tester) async {
    when(() => settingsCubit.stream)
        .thenAnswer((_) => Stream.value(_settingsState()));

    await pumpScreen(tester);
    await tester.pump();
    await tester.pump();

    expect(find.text(failureMessage), findsNothing);
  });

  // The privacy consents moved to Permissions, which is listed on every
  // platform, including the test host without background tasks.
  testWidgets('lists Permissions instead of the privacy consents', (
    tester,
  ) async {
    when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
    await pumpScreen(tester);
    await tester.pump();

    expect(find.text('Permissions'), findsOneWidget);
    final rows = tester
        .widgetList<SettingsListRow>(find.byType(SettingsListRow))
        .map((row) => row.title);
    expect(
      rows,
      containsAllInOrder([
        'Language',
        'Currency',
        'Bitcoin unit',
        'Amount input',
        'Shortcuts',
        'PIN',
        'Screen Privacy',
        'Tor',
        'Permissions',
        'Dark Mode',
        'Payment animations',
      ]),
    );
    expect(find.text('Share usage statistics'), findsNothing);
    expect(find.text('Send error reports'), findsNothing);
    expect(find.text('Error Reporting'), findsNothing);
  });

  testWidgets(
    'language opens a picker sheet and warns on machine translation',
    (tester) async {
      when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => settingsCubit.changeLanguage(any())).thenAnswer((_) async {});
      await pumpScreen(tester);

      await tester.tap(find.text('Language'));
      await tester.pumpAndSettle();
      expect(
        find.byType(BullPickerSheet<PickerChoice<Language>>),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Français'),
        120,
        scrollable: find.descendant(
          of: find.byType(BullPickerSheet<PickerChoice<Language>>),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(find.text('Français'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Français'));
      await tester.pumpAndSettle();

      verify(() => settingsCubit.changeLanguage(Language.franceFrench))
          .called(1);
      expect(find.byType(TranslationWarningBottomSheet), findsOneWidget);
    },
  );

  testWidgets('the default currency is picked in a bottom sheet', (
    tester,
  ) async {
    when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => settingsCubit.changeCurrency(any())).thenAnswer((_) async {});
    await pumpScreen(tester);

    final currencyRow = find.ancestor(
      of: find.text('Currency'),
      matching: find.byType(SettingsListRow),
    );
    expect(
      find.descendant(of: currencyRow, matching: find.textContaining('USD')),
      findsOneWidget,
    );

    await tester.tap(find.text('Currency'));
    await tester.pumpAndSettle();
    expect(find.byType(BullPickerSheet<PickerChoice<String>>), findsOneWidget);

    await tester.tap(find.textContaining('CAD').last);
    await tester.pumpAndSettle();
    verify(() => settingsCubit.changeCurrency('CAD')).called(1);
  });

  testWidgets('Bitcoin unit selection uses the failure-reporting command', (
    tester,
  ) async {
    when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => settingsCubit.setBitcoinUnit(BitcoinUnit.btc))
        .thenAnswer((_) async => const Ok(null));
    when(() => settingsCubit.toggleSatsUnit(false)).thenAnswer((_) async {});
    await pumpScreen(tester);

    final unitRow = find.ancestor(
      of: find.text('Bitcoin unit'),
      matching: find.byType(SettingsSegmentedRow<BitcoinUnit>),
    );
    await tester.tap(
      find.descendant(
        of: find.descendant(of: unitRow, matching: find.byType(BullSegmented)),
        matching: find.text('BTC'),
      ),
    );
    await tester.pumpAndSettle();

    verify(() => settingsCubit.toggleSatsUnit(false)).called(1);
  });

  testWidgets(
    'Bitcoin unit rolls back on failed write and ignores in-flight taps',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final pendingWrite = Completer<void>();
        when(() => settingsCubit.stream)
            .thenAnswer((_) => const Stream.empty());
        when(() => settingsCubit.toggleSatsUnit(false))
            .thenAnswer((_) => pendingWrite.future);
        when(() => settingsCubit.toggleSatsUnit(true)).thenAnswer((_) async {});
        await pumpScreen(tester);
        await tester.pump();

        final unitRow = find.ancestor(
          of: find.text('Bitcoin unit'),
          matching: find.byType(SettingsSegmentedRow<BitcoinUnit>),
        );
        final unitSegmented = find.descendant(
          of: unitRow,
          matching: find.byType(BullSegmented),
        );
        final btcLabel = find.descendant(
          of: unitSegmented,
          matching: find.text('BTC'),
        );
        final satsLabel = find.descendant(
          of: unitSegmented,
          matching: find.text('sats'),
        );

        await tester.tap(btcLabel);
        await tester.pump();

        verify(() => settingsCubit.toggleSatsUnit(false)).called(1);
        expect(
          tester.getSemantics(btcLabel),
          isSemantics(hasEnabledState: true, isEnabled: false),
        );
        expect(
          tester.getSemantics(satsLabel),
          isSemantics(hasEnabledState: true, isEnabled: false),
        );

        await tester.tap(btcLabel);
        await tester.tap(satsLabel);
        await tester.pump();
        verifyNever(() => settingsCubit.toggleSatsUnit(any()));

        pendingWrite.complete();
        await tester.pumpAndSettle();

        expect(
          tester.widget<Text>(satsLabel).style?.color,
          AppColors.light.primaryText,
        );
        expect(
          tester.getSemantics(satsLabel),
          isSemantics(
            hasSelectedState: true,
            isSelected: true,
            hasEnabledState: true,
            isEnabled: true,
          ),
        );
        expect(
          tester.getSemantics(btcLabel),
          isSemantics(
            hasSelectedState: true,
            isSelected: false,
            hasEnabledState: true,
            isEnabled: true,
          ),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('segmented controls expose unique translated setting semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
      await pumpScreen(tester);
      await tester.pump();

      expect(find.bySemanticsLabel('Bitcoin unit, BTC'), findsOneWidget);
      expect(find.bySemanticsLabel('Bitcoin unit, sats'), findsOneWidget);
      expect(find.bySemanticsLabel('Amount input, BTC'), findsOneWidget);
      expect(find.bySemanticsLabel('Amount input, USD'), findsOneWidget);
      expect(find.bySemanticsLabel('BTC'), findsNothing);

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    } finally {
      semantics.dispose();
    }
  });

  for (final environment in [Environment.testnet, Environment.regtest]) {
    testWidgets('Danger Zone keeps shared columns on $environment', (
      tester,
    ) async {
      when(() => settingsCubit.state)
          .thenReturn(_settingsState(environment: environment));
      when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
      await tester.pumpWidget(
        _buildPage(
          settingsCubit: settingsCubit,
          dangerZone: true,
          switches: [
            (_) => SettingsExperimentalFeatureRow(
              icon: environment == Environment.regtest
                  ? Icons.account_balance_wallet_outlined
                  : Icons.visibility_off_outlined,
              title: environment == Environment.regtest
                  ? 'Ark'
                  : 'Silent Payments',
              openLabel: 'Open feature',
              enabled: true,
              onOpen: () {},
              onChanged: (_) {},
            ),
            (_) => SettingsListRow(
              icon: Icons.cloud_sync_outlined,
              title: 'Data backup',
              trailing: SettingsSwitchControl(value: false, onChanged: (_) {}),
            ),
          ],
        ),
      );
      final titles = [
        'Experimental features',
        if (environment == Environment.regtest) 'Ark' else 'Silent Payments',
        'Data backup',
        if (environment == Environment.testnet) 'Exchange testnet credentials',
        'Network',
        'Seed Viewer',
        'BIP85 Deterministic Entropies',
      ];
      Finder row(String title) => find.ancestor(
        of: find.text(title),
        matching: find.byType(BullListRow),
      );
      final left = tester.getTopLeft(find.text(titles.first)).dx;
      final firstIcon = tester
          .getTopLeft(
            find
                .descendant(of: row(titles.first), matching: find.byType(Icon))
                .first,
          )
          .dx;
      final right = tester.getTopRight(row(titles.first)).dx;
      var previousY = double.negativeInfinity;
      for (final title in titles) {
        final y = tester.getTopLeft(find.text(title)).dy;
        expect(y, greaterThan(previousY), reason: title);
        previousY = y;
        expect(tester.getTopLeft(find.text(title)).dx, left, reason: title);
        expect(
          tester
              .getTopLeft(
                find
                    .descendant(of: row(title), matching: find.byType(Icon))
                    .first,
              )
              .dx,
          firstIcon,
          reason: title,
        );
        final item = tester.widget<BullListRow>(row(title));
        final control = switch (item.trailing) {
          final trailing? => find.byWidget(trailing),
          null => find.descendant(
            of: row(title),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is BullGlyph &&
                  widget.shape == BullGlyphShape.chevronRight,
            ),
          ),
        };
        expect(tester.getTopRight(control).dx, right, reason: title);
      }
    });
  }
}
