import 'dart:async';

import 'package:ark_pages/ark_pages.dart' show ArkLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show BullSwitch, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:settings/testing.dart';
import 'package:silent/silent.dart' show SilentAvailability;

class _MockSettingsCubit extends Mock implements SettingsCubit {}

class _MockSilentAvailability extends Mock implements SilentAvailability {}

void main() {
  late _MockSettingsCubit cubit;
  late StreamController<SettingsState> states;

  const baseState = SettingsState(
    storedSettings: SettingsEntity(
      environment: Environment.testnet,
      bitcoinUnit: BitcoinUnit.btc,
      language: Language.unitedStatesEnglish,
      currencyCode: 'CAD',
      hideAmounts: false,
      isSuperuser: true,
      isDevModeEnabled: true,
    ),
    isSpWalletSetup: false,
  );

  setUp(() {
    cubit = _MockSettingsCubit();
    states = StreamController<SettingsState>.broadcast();
    when(() => cubit.state).thenReturn(baseState);
    when(() => cubit.stream).thenAnswer((_) => states.stream);
    when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
    when(cubit.refreshSpWalletSetup).thenAnswer((_) async => false);
    when(() => cubit.setSilentExperimental(any())).thenAnswer((_) async {});
  });

  tearDown(() => states.close());

  Future<void> pumpDangerZone(
    WidgetTester tester, {
    required bool silentEnabled,
  }) async {
    final silent = _MockSilentAvailability();
    when(() => silent.enabled).thenReturn(silentEnabled);
    when(() => silent.showSwitch).thenReturn(true);
    when(() => silent.busy).thenReturn(false);
    when(() => silent.effective).thenReturn(ValueNotifier(silentEnabled));
    await tester.pumpWidget(
      BlocProvider<SettingsCubit>.value(
        value: cubit,
        child: DeveloperSwitchesScope(
          switches: const [],
          silent: silent,
          child: MaterialApp(
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              ...settingsTestLocalizationsDelegates,
              ...bullUiLocalizationsDelegates,
              ArkLocalizations.delegate,
            ],
            supportedLocales: SettingsLocalizations.supportedLocales,
            home: const DangerZoneView(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'turning Silent off always confirms even when isSpWalletSetup is false',
    (tester) async {
      await pumpDangerZone(tester, silentEnabled: true);

      final silentSwitch = find.descendant(
        of: find.ancestor(
          of: find.textContaining('Silent'),
          matching: find.byType(Row),
        ),
        matching: find.byType(BullSwitch),
      );
      expect(silentSwitch, findsOneWidget);

      final onChanged = tester.widget<BullSwitch>(silentSwitch).onChanged;
      expect(onChanged, isNotNull);
      onChanged?.call(false);
      await tester.pumpAndSettle();

      final loc = SettingsLocalizations.of(tester.element(silentSwitch));
      expect(
        find.text(loc.settingsSilentExperimentalOffMessage),
        findsOneWidget,
      );
      verifyNever(() => cubit.setSilentExperimental(false));
    },
  );
}
