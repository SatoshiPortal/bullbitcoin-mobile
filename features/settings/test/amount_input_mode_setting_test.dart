import 'dart:io';

import 'package:preferences/preferences.dart'
    show Environment, Language, SettingsEntity;
import 'package:settings/testing.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bitcoin_price/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _Settings extends Mock implements SettingsCubit {}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    await (FontLoader('Golos Text')..addFont(
          Future.value(
            ByteData.sublistView(
              await File('../../assets/fonts/GolosText.ttf').readAsBytes(),
            ),
          ),
        ))
        .load();
  });

  testWidgets('a failed write keeps the persisted choice', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final cubit = _Settings();
      when(() => cubit.state).thenReturn(
        const SettingsState(
          storedSettings: SettingsEntity(
            environment: Environment.mainnet,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'CAD',
          ),
        ),
      );
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(() => cubit.setStartAmountsInFiat(true))
          .thenAnswer((_) async => const Err(SettingsStorageFailure()));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ...settingsTestLocalizationsDelegates,
          ],
          supportedLocales: SettingsLocalizations.supportedLocales,
          home: BlocProvider<SettingsCubit>.value(
            value: cubit,
            child: const Scaffold(body: AmountInputModeSetting()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(BullSegmented),
          matching: find.text('CAD'),
        ),
      );
      await tester.pumpAndSettle();

      verify(() => cubit.setStartAmountsInFiat(true)).called(1);
      final segmented = tester.widget<BullSegmented>(
        find.byType(BullSegmented),
      );
      expect(segmented.initialValue, '0');
      expect(
        tester.widget<Text>(find.text('BTC')).style?.color,
        AppColors.light.primaryText,
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Amount input, BTC')),
        matchesSemantics(
          label: 'Amount input, BTC',
          isButton: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasFocusAction: true,
          hasTapAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Amount input, CAD')),
        matchesSemantics(
          label: 'Amount input, CAD',
          isButton: true,
          isSelected: false,
          isInMutuallyExclusiveGroup: true,
          hasSelectedState: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasFocusAction: true,
          hasTapAction: true,
        ),
      );

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      semantics.dispose();
    }
  });

  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    testWidgets(
      'amount input setting is a segmented control in ${theme.name}',
      (tester) async {
        tester.view.physicalSize = const Size(402, 874);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final semantics = tester.ensureSemantics();
        try {
          final cubit = _Settings();
          when(() => cubit.state).thenReturn(
            const SettingsState(
              storedSettings: SettingsEntity(
                environment: Environment.mainnet,
                bitcoinUnit: BitcoinUnit.sats,
                currencyCode: 'CAD',
                hideAmounts: false,
              ),
            ),
          );
          when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
          when(() => cubit.setStartAmountsInFiat(true))
              .thenAnswer((_) async => const Ok(null));

          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('en'),
              theme: AppTheme.themeData(theme),
              localizationsDelegates: const [
                bullUiLocalizationsDelegate,
                ...settingsTestLocalizationsDelegates,
              ],
              supportedLocales: SettingsLocalizations.supportedLocales,
              home: MultiBlocProvider(
                providers: [
                  BlocProvider<SettingsCubit>.value(value: cubit),
                  BitcoinPriceFixture.prices(
                    availableCurrencies: const ['CAD', 'USD', 'EUR'],
                  ),
                ],
                child: const AppSettingsView(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Amount input'), findsOneWidget);
          final amountRow = find.ancestor(
            of: find.text('Amount input'),
            matching: find.byType(BullListRow),
          );
          final segmented = find.descendant(
            of: amountRow,
            matching: find.byType(BullSegmented),
          );
          expect(tester.getSize(segmented), const Size(120, 48));
          expect(
            find.descendant(of: segmented, matching: find.text('BTC')),
            findsOneWidget,
          );
          expect(
            find.descendant(of: segmented, matching: find.text('CAD')),
            findsOneWidget,
          );
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          expect(find.bySemanticsLabel('Bitcoin unit, BTC'), findsOneWidget);
          expect(find.bySemanticsLabel('Bitcoin unit, sats'), findsOneWidget);
          expect(find.bySemanticsLabel('Amount input, BTC'), findsOneWidget);
          expect(find.bySemanticsLabel('Amount input, CAD'), findsOneWidget);
          expect(find.bySemanticsLabel('BTC'), findsNothing);
          // A picker row reads its title once, followed by its value.
          expect(
            find.bySemanticsLabel(RegExp('Currency\nCurrency')),
            findsNothing,
          );
          await tester.tap(
            find.descendant(of: segmented, matching: find.text('CAD')),
          );
          await tester.pumpAndSettle();
          verify(() => cubit.setStartAmountsInFiat(true)).called(1);
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  testWidgets('amount input stacks cleanly in French at 200% text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    try {
      final cubit = _Settings();
      when(() => cubit.state).thenReturn(
        const SettingsState(
          storedSettings: SettingsEntity(
            environment: Environment.mainnet,
            language: Language.franceFrench,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'CAD',
            hideAmounts: false,
          ),
        ),
      );
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('fr'),
          theme: AppTheme.themeData(AppThemeType.dark),
          localizationsDelegates: const [
            bullUiLocalizationsDelegate,
            ...settingsTestLocalizationsDelegates,
          ],
          supportedLocales: SettingsLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: MultiBlocProvider(
            providers: [
              BlocProvider<SettingsCubit>.value(value: cubit),
              BitcoinPriceFixture.prices(
                availableCurrencies: const ['CAD', 'USD', 'EUR'],
              ),
            ],
            child: const AppSettingsView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Saisie montant'), findsOneWidget);
      expect(find.bySemanticsLabel('Unité Bitcoin, BTC'), findsOneWidget);
      expect(find.bySemanticsLabel('Saisie montant, BTC'), findsOneWidget);
      expect(find.bySemanticsLabel('BTC'), findsNothing);
      final controls = find.byType(BullSegmented);
      expect(controls, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        expect(tester.getSize(controls.at(i)).width, greaterThan(300));
      }
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    } finally {
      semantics.dispose();
    }
  });
}
