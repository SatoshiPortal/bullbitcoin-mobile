import 'package:bull_ark/bull_ark.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
  final ValueNotifier<bool> _effective;

  _Availability({required this.showSwitch, bool initialEnabled = true})
    : _effective = ValueNotifier(initialEnabled);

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

SettingsState _dangerZoneState({
  Environment network = Environment.testnet,
  bool isSpWalletSetup = false,
}) => SettingsState(
  isSpWalletSetup: isSpWalletSetup,
  storedSettings: SettingsEntity(
    environment: network,
    bitcoinUnit: BitcoinUnit.sats,
    currencyCode: 'USD',
    isSuperuser: true,
    isDevModeEnabled: true,
  ),
);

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
        _dangerZoneState(network: network, isSpWalletSetup: configured),
      );
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
      when(cubit.refreshSpWalletSetup).thenAnswer((_) async => configured);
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
        if (!isArk && configured) {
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
        } else if (!isArk) {
          expect(button('Turn off'), findsNothing);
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

  Future<void> pumpSilentRouter(
    WidgetTester tester, {
    required _Cubit cubit,
    required _Availability silent,
    required WidgetBuilder setupBuilder,
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const DangerZoneView()),
        GoRoute(
          name: 'spSetup',
          path: '/sp-setup',
          builder: (context, _) => setupBuilder(context),
        ),
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('Wallet Home')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider<SettingsCubit>.value(
        value: cubit,
        child: DeveloperSwitchesScope(
          silent: silent,
          notifier: silent,
          switches: const [],
          child: MaterialApp.router(
            theme: AppTheme.themeData(AppThemeType.light),
            localizationsDelegates: [
              ...settingsTestLocalizationsDelegates,
              ...bullUiLocalizationsDelegates,
            ],
            routerConfig: router,
          ),
        ),
      ),
    );
  }

  testWidgets(
    'turning Silent Payments on without a wallet opens setup and reverts off if cancelled',
    (tester) async {
      final silent = _Availability(showSwitch: true, initialEnabled: false);
      addTearDown(silent.dispose);
      final cubit = _Cubit();
      when(() => cubit.state).thenReturn(_dangerZoneState());
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
      when(cubit.refreshSpWalletSetup).thenAnswer((_) async => false);
      when(() => cubit.setSilentExperimental(true))
          .thenAnswer((_) async => silent.setEnabled(true));
      when(() => cubit.setSilentExperimental(false))
          .thenAnswer((_) async => silent.setEnabled(false));

      await pumpSilentRouter(
        tester,
        cubit: cubit,
        silent: silent,
        setupBuilder: (context) => Scaffold(
          body: Column(
            children: [
              const Text('SP Setup Stub'),
              TextButton(
                onPressed: () => context.pop(),
                child: const Text('Cancel Setup'),
              ),
            ],
          ),
        ),
      );

      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is BullSwitch && widget.semanticLabel == 'Silent Payments',
      );
      expect(tester.widget<BullSwitch>(toggle).value, false);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(find.text('SP Setup Stub'), findsOneWidget);
      expect(silent.enabled, true);
      verify(() => cubit.setSilentExperimental(true)).called(1);

      await tester.tap(find.text('Cancel Setup'));
      await tester.pumpAndSettle();

      verify(cubit.refreshSpWalletSetup).called(1);
      verify(() => cubit.setSilentExperimental(false)).called(1);
      expect(silent.enabled, false);
      expect(tester.widget<BullSwitch>(toggle).value, false);
    },
  );

  testWidgets(
    'turning Silent Payments on stays on when setup creates a wallet',
    (tester) async {
      final silent = _Availability(showSwitch: true, initialEnabled: false);
      addTearDown(silent.dispose);
      final cubit = _Cubit();
      when(() => cubit.state).thenReturn(_dangerZoneState());
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
      when(cubit.refreshSpWalletSetup).thenAnswer((_) async => true);
      when(() => cubit.setSilentExperimental(true))
          .thenAnswer((_) async => silent.setEnabled(true));

      await pumpSilentRouter(
        tester,
        cubit: cubit,
        silent: silent,
        setupBuilder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => context.pop(),
            child: const Text('Finish Setup'),
          ),
        ),
      );

      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is BullSwitch && widget.semanticLabel == 'Silent Payments',
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Finish Setup'));
      await tester.pumpAndSettle();

      verify(cubit.refreshSpWalletSetup).called(1);
      verifyNever(() => cubit.setSilentExperimental(false));
      expect(silent.enabled, true);
    },
  );

  testWidgets(
    'turning Silent Payments on does not open setup if enabling fails',
    (tester) async {
      final silent = _Availability(showSwitch: true, initialEnabled: false);
      addTearDown(silent.dispose);
      final cubit = _Cubit();
      when(() => cubit.state).thenReturn(_dangerZoneState());
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
      when(() => cubit.setSilentExperimental(true)).thenAnswer((_) async {});

      await pumpSilentRouter(
        tester,
        cubit: cubit,
        silent: silent,
        setupBuilder: (_) => const Scaffold(body: Text('SP Setup Stub')),
      );

      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is BullSwitch && widget.semanticLabel == 'Silent Payments',
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(find.text('SP Setup Stub'), findsNothing);
      verifyNever(cubit.refreshSpWalletSetup);
      verifyNever(() => cubit.setSilentExperimental(false));
      expect(tester.widget<BullSwitch>(toggle).value, false);
    },
  );

  testWidgets(
    'turning Silent Payments on does not revert when setup verification fails',
    (tester) async {
      final silent = _Availability(showSwitch: true, initialEnabled: false);
      addTearDown(silent.dispose);
      final cubit = _Cubit();
      when(() => cubit.state).thenReturn(_dangerZoneState());
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
      when(cubit.checkSpWalletSetup).thenAnswer((_) async {});
      when(cubit.refreshSpWalletSetup).thenAnswer((_) async => null);
      when(() => cubit.setSilentExperimental(true))
          .thenAnswer((_) async => silent.setEnabled(true));

      await pumpSilentRouter(
        tester,
        cubit: cubit,
        silent: silent,
        setupBuilder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => context.pop(),
            child: const Text('Back'),
          ),
        ),
      );

      final toggle = find.byWidgetPredicate(
        (widget) =>
            widget is BullSwitch && widget.semanticLabel == 'Silent Payments',
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      verify(cubit.refreshSpWalletSetup).called(1);
      verifyNever(() => cubit.setSilentExperimental(false));
      expect(silent.enabled, true);
    },
  );
}
