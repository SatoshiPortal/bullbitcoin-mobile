import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show
        BullButton,
        BullDropdown,
        BullFadingLinearProgress,
        BullLabeledTextInput,
        BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/usecases/get_sp_backend_defaults_usecase.dart';
import 'package:silent/src/presentation/sp_backend_form.dart';
import 'package:silent/src/presentation/sp_setup_cubit.dart';
import 'package:silent/src/domain/usecases/test_sp_backend_usecase.dart';
import 'package:silent/src/presentation/sp_connection_status.dart';
import 'package:silent/src/presentation/sp_setup_state.dart';
import 'package:silent/src/views/sp_setup_view.dart';
import 'package:silent/localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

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
    BullUiLocalizations.delegate,
    SilentLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  home: BlocProvider<SpSetupCubit>.value(
    value: cubit,
    child: const SpSetupView(successRedirectPath: '/wallet'),
  ),
);

final _create = find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == 'Create',
);

/// The URL fields live in the server sheet, opened from the server rows.
Future<void> _openServers(WidgetTester tester) async {
  await tester.tap(find.text('Blindbit URL'));
  // A busy form animates its progress, so pump past the sheet transition
  // rather than settling.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  group('SpSetupView', () {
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

      expect(find.text('New Silent Payments wallet'), findsOneWidget);
      expect(_create, findsOneWidget);
    });

    testWidgets('renders the active network without a selector', (
      tester,
    ) async {
      final cubit = _FakeSpSetupCubit(const SpSetupState());

      await tester.pumpWidget(_buildPage(cubit));
      await _openServers(tester);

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
      await _openServers(tester);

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
      await _openServers(tester);

      expect(find.text('Fetch regtest defaults'), findsNothing);
    });

    testWidgets('shows progress indicator when isCreating', (tester) async {
      final cubit = _FakeSpSetupCubit(const SpSetupState(isCreating: true));

      await tester.pumpWidget(_buildPage(cubit));

      // The page's own progress bar; the Create button shows its own loading state.
      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        isTrue,
      );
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

      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        isTrue,
      );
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
      await _openServers(tester);

      expect(find.byType(BullLabeledTextInput), findsNWidgets(2));
    });

    testWidgets('the URL inputs stay on one line', (tester) async {
      final cubit = _FakeSpSetupCubit(const SpSetupState());

      await tester.pumpWidget(_buildPage(cubit));
      await _openServers(tester);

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
      await _openServers(tester);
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
      // The sheet's fields take the new text on the frame after the rebuild.
      await tester.pump();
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
      await _openServers(tester);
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

      expect(_create, findsOneWidget);
    });
  });

  group('SpSetupView interactions', () {
    late _MockSpSetupCubit cubit;

    setUpAll(() {
      registerFallbackValue(BitcoinNetwork.regtest);
    });

    Widget buildMockPage(_MockSpSetupCubit c) => MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        BullUiLocalizations.delegate,
        SilentLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: SilentLocalizations.supportedLocales,
      home: BlocProvider<SpSetupCubit>.value(
        value: c,
        child: const SpSetupView(successRedirectPath: '/wallet'),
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

      expect(_create, findsOneWidget);
      await tester.tap(_create);
      await tester.pump();

      verify(() => cubit.create()).called(1);
    });

    testWidgets('typing in Blindbit field calls setBlindbitUrl', (
      tester,
    ) async {
      seed(const SpSetupState());

      await tester.pumpWidget(buildMockPage(cubit));
      await _openServers(tester);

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
      await _openServers(tester);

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
      await _openServers(tester);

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
      await _openServers(tester);

      expect(find.text('Fetch regtest defaults'), findsOneWidget);
      await tester.tap(find.text('Fetch regtest defaults'));
      await tester.pump();

      verify(() => cubit.fetchRegtestDefaults()).called(1);
    });
  });
}
