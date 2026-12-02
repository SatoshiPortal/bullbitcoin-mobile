import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:settings/testing.dart';
import 'package:bull_ui/app_theme.dart';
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

Widget _buildPage({required SettingsCubit settingsCubit}) => MaterialApp(
  theme: AppTheme.themeData(AppThemeType.light),
  localizationsDelegates: settingsTestLocalizationsDelegates,
  supportedLocales: SettingsLocalizations.supportedLocales,
  home: BlocProvider<SettingsCubit>.value(
    value: settingsCubit,
    child: const WalletSettingsScreen(),
  ),
);

void main() {
  late _MockSettingsCubit settingsCubit;

  setUp(() {
    settingsCubit = _MockSettingsCubit();
    when(() => settingsCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => settingsCubit.checkSpWalletSetup()).thenAnswer((_) async {});
  });

  // A regular user: Silent Payments no longer needs superuser or dev mode.
  Future<void> pumpScreen(
    WidgetTester tester, {
    required bool isSpWalletSetup,
  }) async {
    when(() => settingsCubit.state).thenReturn(
      _settingsState(
        isSuperuser: false,
        isDevModeEnabled: false,
        isSpWalletSetup: isSpWalletSetup,
      ),
    );
    await tester.pumpWidget(_buildPage(settingsCubit: settingsCubit));
  }

  testWidgets('not set up offers to create the wallet', (tester) async {
    await pumpScreen(tester, isSpWalletSetup: false);

    expect(find.text('Create Silent Payments Wallet'), findsOneWidget);
    expect(find.text('Silent Payments'), findsNothing);
  });

  testWidgets('set up opens Silent Payments, right below Payjoin', (
    tester,
  ) async {
    await pumpScreen(tester, isSpWalletSetup: true);

    expect(find.text('Silent Payments'), findsOneWidget);
    expect(find.text('Create Silent Payments Wallet'), findsNothing);
    final payjoin = tester.getTopLeft(find.text('Payjoin')).dy;
    final silent = tester.getTopLeft(find.text('Silent Payments')).dy;
    expect(silent, greaterThan(payjoin));
  });

  testWidgets('refreshes the SP setup flag on entry', (tester) async {
    await pumpScreen(tester, isSpWalletSetup: false);

    verify(() => settingsCubit.checkSpWalletSetup()).called(1);
  });
}
