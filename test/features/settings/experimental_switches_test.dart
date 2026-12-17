import 'package:bull_ark/bull_ark.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:settings/testing.dart';
import 'package:silent/silent.dart';

class _Cubit extends Mock implements SettingsCubit {}

final class _Availability extends ChangeNotifier
    implements ArkAvailability, SilentAvailability {
  @override
  final bool showSwitch;
  final _effective = ValueNotifier(true);

  _Availability({required this.showSwitch});

  @override
  ValueListenable<bool> get effective => _effective;
  @override
  bool get enabled => _effective.value;
  @override
  bool get busy => false;

  void setEnabled(bool value) {
    _effective.value = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _effective.dispose();
    super.dispose();
  }
}

void main() {
  for (final (network, configured) in [
    (Environment.regtest, false),
    (Environment.testnet, false),
    (Environment.testnet, true),
  ]) {
    testWidgets('Danger Zone switch on $network, configured=$configured', (
      tester,
    ) async {
      final isArk = network == Environment.regtest;
      final ark = _Availability(showSwitch: isArk);
      final silent = _Availability(showSwitch: !isArk);
      addTearDown(ark.dispose);
      addTearDown(silent.dispose);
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
      when(() => cubit.setArkExperimental(false))
          .thenAnswer((_) async => ark.setEnabled(false));
      when(() => cubit.setSilentExperimental(false))
          .thenAnswer((_) async => silent.setEnabled(false));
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
              notifier: Listenable.merge([ark, silent]),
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
          verifyNever(() => cubit.setSilentExperimental(false));
          expect(open, findsOneWidget);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          await tester.tap(button('Turn off'));
          await tester.pumpAndSettle();
          verify(() => cubit.setSilentExperimental(false)).called(1);
        } else {
          verify(() => cubit.setArkExperimental(false)).called(1);
        }
        expect(open, findsNothing);
        expect(tester.widget<BullSwitch>(toggle).value, false);
      } finally {
        semantics.dispose();
      }
    });
  }
}
