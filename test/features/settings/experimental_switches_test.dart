import 'package:bull_ark/bull_ark.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:settings/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:silent/silent.dart';

class _Preferences extends Mock implements Preferences {}

class _Cubit extends Mock implements SettingsCubit {}

class _Wallet extends Mock implements Silent {}

void main() {
  for (final (network, configured) in [
    (Environment.regtest, false),
    (Environment.testnet, false),
    (Environment.testnet, true),
  ]) {
    testWidgets('Danger Zone switch on $network, configured=$configured', (
      tester,
    ) async {
      final platform = SharedPreferencesAsyncPlatform.instance;
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      addTearDown(() => SharedPreferencesAsyncPlatform.instance = platform);
      final preferences = _Preferences();
      when(preferences.readDeveloperEnvironment).thenAnswer(
        (_) async => Ok((
          environment: network,
          isSuperuser: true,
          isDevModeEnabled: true,
        )),
      );
      when(preferences.watchDeveloperEnvironment)
          .thenAnswer((_) => const Stream.empty());
      final cubit = _Cubit();
      when(() => cubit.state).thenReturn(
        SettingsState(
          isSpWalletSetup: configured,
          storedSettings: SettingsEntity(
            environment: network,
            bitcoinUnit: BitcoinUnit.sats,
            currencyCode: 'USD',
            isSuperuser: true,
            isDevModeEnabled: true,
          ),
        ),
      );
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
      final wallet = _Wallet();
      var failRevoke = true;
      when(wallet.revoke).thenAnswer(
        (_) async => failRevoke
            ? const Err(SilentUnexpected('fixture'))
            : const Ok(null),
      );
      final (ark, silent) =
          (await tester.runAsync(
            () async => (
              await ArkAvailability.open(preferences),
              await SilentAvailability.open(preferences),
            ),
          )) ??
          (throw StateError('Feature preferences did not open'));
      addTearDown(ark.close);
      addTearDown(silent.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: [
            ...settingsTestLocalizationsDelegates,
            ...bullUiLocalizationsDelegates,
          ],
          home: BlocProvider<SettingsCubit>.value(
            value: cubit,
            child: DeveloperSwitchesScope(
              ark: ark,
              silent: silent,
              silentWallet: wallet,
              switches: [
                (_) => SettingsListRow(
                  icon: Icons.cloud_sync_outlined,
                  title: 'Data backup',
                  trailing: SettingsSwitchControl(
                    value: false,
                    onChanged: (_) {},
                  ),
                ),
              ],
              child: const DangerZoneView(),
            ),
          ),
        ),
      );
      final semantics = tester.ensureSemantics();
      final isArk = network == Environment.regtest;
      final feature = isArk ? 'Ark' : 'Silent Payments';
      final open = find.bySemanticsLabel('Open $feature');
      final toggle = find.byWidgetPredicate(
        (widget) => widget is BullSwitch && widget.semanticLabel == feature,
      );
      Finder button(String label) => find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == label,
      );
      try {
        expect(find.byType(SettingsExperimentalFeatureRow), findsOneWidget);
        expect(find.text(feature), findsOneWidget);
        expect(find.text('Create Silent Payments Wallet'), findsNothing);
        expect(find.text('Silent Payments Wallet Settings'), findsNothing);
        expect(open, findsOneWidget);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        if (!isArk) {
          expect(button('Turn off'), findsOneWidget);
          await tester.tap(button('Cancel'));
          await tester.pumpAndSettle();
          verifyNever(wallet.revoke);
          expect(open, findsOneWidget);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          await tester.tap(button('Turn off'));
          await tester.pumpAndSettle();
          verify(wallet.revoke).called(1);
          expect(find.text('Oops! Something went wrong'), findsOneWidget);
          expect(open, findsOneWidget);
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          failRevoke = false;
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          await tester.tap(button('Turn off'));
          await tester.pumpAndSettle();
          verify(wallet.revoke).called(1);
        }
        expect(open, findsNothing);
        expect(tester.widget<BullSwitch>(toggle).value, false);
      } finally {
        semantics.dispose();
      }
    });
  }
}
