import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show BullDropdown, BullLabeledTextInput, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:go_router/go_router.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_backend_defaults_usecase.dart';
import 'package:silent/src/presentation/sp_backend_form.dart';
import 'package:silent/src/presentation/sp_setup_cubit.dart';
import 'package:silent/src/domain/usecases/test_sp_backend_usecase.dart';
import 'package:silent/src/presentation/sp_connection_status.dart';
import 'package:silent/src/presentation/sp_setup_state.dart';
import 'package:silent/src/ui/screens/sp_setup_screen.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:silent/localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../sp_cubit_harness.dart';
import '../../sp_test_streams.dart';

// bloc_test is not a dependency in this repo, so we build the mock directly on
// mocktail's Mock and stub the BlocBase surface (state + stream + close) that
// BlocProvider/BlocConsumer rely on.
class _MockSpSetupCubit extends Mock implements SpSetupCubit {}

class _FakeSpSetupCubit extends Cubit<SpSetupState> implements SpSetupCubit {
  _FakeSpSetupCubit(super.initialState);

  // Drives a programmatic state change (defaults landing, network switch) so a
  // test can assert the URL fields follow the state.
  void pushState(SpSetupState state) => emit(state);

  @override
  Future<void> create() async {}

  @override
  Future<void> fetchRegtestDefaults() async {}

  @override
  void setBlindbitUrl(String url) {}

  @override
  void setElectrumUrl(String url) {}

  @override
  Future<void> setNetwork(BitcoinNetwork n) async {}

  @override
  void setScanStart(SpScanStart scanStart) =>
      emit(state.copyWith(scanStart: scanStart));

  @override
  Future<void> testBlindbit() async {}

  @override
  Future<void> testElectrum() async {}

  @override
  TestSpBackendUsecase get backendTestUsecase => throw UnimplementedError();

  @override
  GetSpBackendDefaultsUsecase get getBackendDefaultsUsecase =>
      throw UnimplementedError();
}

Widget _buildPage(_FakeSpSetupCubit cubit) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    SilentLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  home: BlocProvider<SpSetupCubit>.value(
    value: cubit,
    child: const SpSetupScreen(successRedirectPath: '/wallet'),
  ),
);

void main() {
  for (final systemBack in [false, true]) {
    testWidgets(
      'historical setup Back opens Wallet Detail (system=$systemBack)',
      (tester) async {
        final setup = _FakeSpSetupCubit(
          const SpSetupState(scanStart: SpScanStart.earlierBlock),
        );
        final harness = SpCubitHarness();
        when(() => harness.loadUsecase.execute()).thenAnswer(
          (_) async =>
              Ok(spWalletData(chainTip: 900000, minBirthdayHeight: 709632)),
        );
        when(() => harness.watchUsecase.execute())
            .thenAnswer((_) => openSpNotificationStream());

        final router = GoRouter(
          initialLocation: SpSetupRoute.spSetup.path,
          redirect: (_, state) => spRedirect(
            state.uri.path,
            environment: NetworkEnv.mainnet,
            isSuperuser: true,
            isDevModeEnabled: true,
            isSpWalletSetup: setup.state.created,
            gateClosedRedirectPath: '/wallet',
          ),
          routes: [
            GoRoute(
              path: '/wallet',
              builder: (_, _) => const Scaffold(body: Text('Wallet Home')),
            ),
            SpSetupRouter.route(
              successRedirectPath: '/wallet',
              createSetupCubit: () => setup,
            ),
            SpRouter.route(
              createCubit: harness.build,
              createSettingsCubit: () => throw UnimplementedError(),
              openSend: (_) {},
              exitRedirectPath: '/wallet',
              balanceBuilder: (_, amount) => Text('Balance $amount'),
              settingsIconBuilder: (_) => const Icon(Icons.settings),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              bullUiLocalizationsDelegate,
              ...SilentLocalizations.localizationsDelegates,
            ],
            supportedLocales: SilentLocalizations.supportedLocales,
          ),
        );
        expect(find.text('Create Silent Payments Wallet'), findsOneWidget);
        setup.pushState(setup.state.copyWith(created: true));
        await tester.pumpAndSettle();
        expect(find.text('Start scan from 709632'), findsOneWidget);
        expect(find.text('Create Silent Payments Wallet'), findsNothing);

        if (systemBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byType(BackButton));
        }
        await tester.pumpAndSettle();
        expect(find.text('Silent Payment Wallet'), findsOneWidget);
        expect(find.text('Create Silent Payments Wallet'), findsNothing);
        expect(find.text('Wallet Home'), findsNothing);
      },
    );
  }

  group('SpSetupScreen', () {
    testWidgets('renders title and Create button', (tester) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(
          form: SpBackendForm(
            blindbitUrl: 'http://b.local',
            electrumUrl: 'tcp://e.local:1',
          ),
        ),
      );

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.text('Create Silent Payments Wallet'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
    });

    testWidgets('renders the active network without a selector', (
      tester,
    ) async {
      final cubit = _FakeSpSetupCubit(const SpSetupState());

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.byType(BullDropdown<BitcoinNetwork>), findsNothing);
      expect(find.text(BitcoinNetwork.mainnet.name), findsOneWidget);
    });

    testWidgets('shows Fetch defaults button for regtest network', (
      tester,
    ) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(
          form: SpBackendForm(network: BitcoinNetwork.regtest),
        ),
      );

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.text('Fetch regtest defaults'), findsOneWidget);
    });

    testWidgets('hides Fetch defaults button for bitcoin network', (
      tester,
    ) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(
          form: SpBackendForm(network: BitcoinNetwork.mainnet),
        ),
      );

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.text('Fetch regtest defaults'), findsNothing);
    });

    testWidgets('shows progress indicator when isCreating', (tester) async {
      final cubit = _FakeSpSetupCubit(const SpSetupState(isCreating: true));

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('shows progress indicator when isFetchingDefaults', (
      tester,
    ) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(
          form: SpBackendForm(
            network: BitcoinNetwork.regtest,
            isFetchingDefaults: true,
          ),
        ),
      );

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('shows error banner when error is non-null', (tester) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(
          form: SpBackendForm(error: SilentUnexpected('diagnostic detail')),
        ),
      );

      await tester.pumpWidget(_buildPage(cubit));

      // The catch-all failure renders the generic localized message, never the
      // raw logMessage.
      expect(find.text('Oops! Something went wrong'), findsOneWidget);
    });

    testWidgets('shows two text inputs for the URLs', (tester) async {
      final cubit = _FakeSpSetupCubit(const SpSetupState());

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.byType(BullLabeledTextInput), findsNWidgets(2));
    });

    testWidgets('the URL inputs stay on one line', (tester) async {
      final cubit = _FakeSpSetupCubit(const SpSetupState());

      await tester.pumpWidget(_buildPage(cubit));

      // Left unbounded the fields wrap and grow as the URL gets longer.
      final inputs = tester.widgetList<BullLabeledTextInput>(
        find.byType(BullLabeledTextInput),
      );
      expect(inputs.map((input) => input.maxLines), everyElement(1));
    });

    testWidgets('URL fields fill when defaults land programmatically', (
      tester,
    ) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(form: SpBackendForm(isFetchingDefaults: true)),
      );

      await tester.pumpWidget(_buildPage(cubit));
      expect(
        find.widgetWithText(BullLabeledTextInput, 'http://b.default'),
        findsNothing,
      );

      cubit.pushState(
        const SpSetupState(
          form: SpBackendForm(
            blindbitUrl: 'http://b.default',
            electrumUrl: 'tcp://e.default:1',
          ),
        ),
      );
      await tester.pump();

      expect(
        find.widgetWithText(BullLabeledTextInput, 'http://b.default'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(BullLabeledTextInput, 'tcp://e.default:1'),
        findsOneWidget,
      );
    });

    testWidgets('URL fields follow a network switch', (tester) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(
          form: SpBackendForm(
            network: BitcoinNetwork.regtest,
            blindbitUrl: 'http://regtest.blindbit',
            electrumUrl: 'tcp://regtest.electrum:1',
          ),
        ),
      );

      await tester.pumpWidget(_buildPage(cubit));
      expect(
        find.widgetWithText(BullLabeledTextInput, 'http://regtest.blindbit'),
        findsOneWidget,
      );

      cubit.pushState(
        const SpSetupState(
          form: SpBackendForm(
            network: BitcoinNetwork.mainnet,
            blindbitUrl: 'http://bitcoin.blindbit',
            electrumUrl: 'ssl://bitcoin.electrum:2',
          ),
        ),
      );
      await tester.pump();

      expect(
        find.widgetWithText(BullLabeledTextInput, 'http://regtest.blindbit'),
        findsNothing,
      );
      expect(
        find.widgetWithText(BullLabeledTextInput, 'http://bitcoin.blindbit'),
        findsOneWidget,
      );
    });

    testWidgets('Create button is visible', (tester) async {
      final cubit = _FakeSpSetupCubit(
        const SpSetupState(
          form: SpBackendForm(
            blindbitUrl: 'http://b.local',
            electrumUrl: 'tcp://e.local:1',
          ),
        ),
      );

      await tester.pumpWidget(_buildPage(cubit));

      expect(find.text('Create'), findsOneWidget);
    });
  });

  group('SpSetupScreen interactions', () {
    late _MockSpSetupCubit cubit;

    setUpAll(() {
      registerFallbackValue(BitcoinNetwork.regtest);
    });

    Widget buildMockPage(_MockSpSetupCubit c) => MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        SilentLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: SilentLocalizations.supportedLocales,
      home: BlocProvider<SpSetupCubit>.value(
        value: c,
        child: const SpSetupScreen(successRedirectPath: '/wallet'),
      ),
    );

    void seed(SpSetupState state) {
      when(() => cubit.state).thenReturn(state);
      when(() => cubit.stream)
          .thenAnswer((_) => const Stream<SpSetupState>.empty());
    }

    setUp(() {
      cubit = _MockSpSetupCubit();
      when(() => cubit.close()).thenAnswer((_) async {});
      when(() => cubit.create()).thenAnswer((_) async {});
      when(() => cubit.fetchRegtestDefaults()).thenAnswer((_) async {});
      when(() => cubit.setNetwork(any())).thenAnswer((_) async {});
      when(() => cubit.setBlindbitUrl(any())).thenReturn(null);
      when(() => cubit.setElectrumUrl(any())).thenReturn(null);
    });

    testWidgets('tapping Create calls cubit.create() once', (tester) async {
      // Create button is only enabled when both URLs are non-empty and tested.
      seed(
        const SpSetupState(
          form: SpBackendForm(
            blindbitUrl: 'http://b.local',
            electrumUrl: 'tcp://e.local:1',
            blindbitStatus: SpConnectionStatus.ok,
            electrumStatus: SpConnectionStatus.ok,
          ),
        ),
      );

      await tester.pumpWidget(buildMockPage(cubit));

      expect(find.text('Create'), findsOneWidget);
      // The themed form is taller than the test surface, so Create starts
      // below the fold.
      await tester.ensureVisible(find.text('Create'));
      await tester.tap(find.text('Create'));
      await tester.pump();

      verify(() => cubit.create()).called(1);
    });

    testWidgets('typing in Blindbit field calls setBlindbitUrl', (
      tester,
    ) async {
      seed(const SpSetupState());

      await tester.pumpWidget(buildMockPage(cubit));

      final field = find.widgetWithText(BullLabeledTextInput, 'Blindbit URL');
      expect(field, findsOneWidget);
      await tester.enterText(field, 'http://typed.blindbit');

      verify(() => cubit.setBlindbitUrl('http://typed.blindbit')).called(1);
    });

    testWidgets('typing in Electrum field calls setElectrumUrl', (
      tester,
    ) async {
      seed(const SpSetupState());

      await tester.pumpWidget(buildMockPage(cubit));

      final field = find.widgetWithText(BullLabeledTextInput, 'Electrum URL');
      expect(field, findsOneWidget);
      await tester.enterText(field, 'tcp://typed.electrum:50001');

      verify(() => cubit.setElectrumUrl('tcp://typed.electrum:50001'))
          .called(1);
    });

    testWidgets('shows the active network without a selector', (tester) async {
      seed(
        const SpSetupState(
          form: SpBackendForm(network: BitcoinNetwork.regtest),
        ),
      );

      await tester.pumpWidget(buildMockPage(cubit));

      expect(find.byType(BullDropdown<BitcoinNetwork>), findsNothing);
      expect(find.text(BitcoinNetwork.regtest.name), findsOneWidget);
      verifyNever(() => cubit.setNetwork(any()));
    });

    testWidgets('tapping Fetch regtest defaults calls fetchRegtestDefaults', (
      tester,
    ) async {
      seed(
        const SpSetupState(
          form: SpBackendForm(network: BitcoinNetwork.regtest),
        ),
      );

      await tester.pumpWidget(buildMockPage(cubit));

      expect(find.text('Fetch regtest defaults'), findsOneWidget);
      await tester.tap(find.text('Fetch regtest defaults'));
      await tester.pump();

      verify(() => cubit.fetchRegtestDefaults()).called(1);
    });
  });
}
