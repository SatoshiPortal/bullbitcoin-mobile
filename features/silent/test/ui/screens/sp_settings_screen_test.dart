import 'package:bull_ui/testing.dart';
import 'package:silent/src/presentation/sp_backend_form.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_connection_status.dart';
import 'package:silent/src/presentation/sp_settings_cubit.dart';
import 'package:silent/src/presentation/sp_settings_state.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/ui/screens/sp_settings_screen.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullConfirmDialog,
        BullDropdown,
        BullSettingsEntryItem,
        bullUiLocalizationsDelegate;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:silent/localizations.dart';

// Stands in for the wallet home the composition root injects.
const _exitPath = '/exit-target';

class _MockSpCubit extends Mock implements SpCubit {}

class _MockSpSettingsCubit extends Mock implements SpSettingsCubit {}

Widget _buildPage({
  required SpCubit spCubit,
  required SpSettingsCubit settingsCubit,
}) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: SilentLocalizations.localizationsDelegates,
  supportedLocales: SilentLocalizations.supportedLocales,
  home: MultiBlocProvider(
    providers: [
      BlocProvider<SpCubit>.value(value: spCubit),
      BlocProvider<SpSettingsCubit>.value(value: settingsCubit),
    ],
    child: const SpSettingsScreen(exitRedirectPath: _exitPath),
  ),
);

Widget _buildRouterPage({
  required SpCubit spCubit,
  required SpSettingsCubit settingsCubit,
}) {
  final router = GoRouter(
    initialLocation: SpRoute.spSettings.path,
    routes: [
      SpRouter.route(
        createCubit: () => spCubit,
        createSettingsCubit: () => settingsCubit,
        openSend: (_) {},
        exitRedirectPath: _exitPath,
        balanceBuilder: (_, amount) => Text('Balance $amount'),
        settingsIconBuilder: (_) => const Icon(Icons.settings),
      ),
      GoRoute(
        path: _exitPath,
        builder: (context, state) => const Scaffold(body: Text('Exit target')),
      ),
    ],
  );
  addTearDown(router.dispose);
  return MaterialApp.router(
    theme: ThemeData(extensions: testBullExtensions),
    routerConfig: router,
    localizationsDelegates: const [
      bullUiLocalizationsDelegate,
      ...SilentLocalizations.localizationsDelegates,
    ],
    supportedLocales: SilentLocalizations.supportedLocales,
  );
}

void main() {
  late _MockSpCubit spCubit;
  late _MockSpSettingsCubit settingsCubit;

  setUpAll(() {
    registerFallbackValue(BitcoinNetwork.regtest);
  });

  setUp(() {
    spCubit = _MockSpCubit();
    settingsCubit = _MockSpSettingsCubit();
    when(() => spCubit.state)
        .thenReturn(const SpState(network: BitcoinNetwork.mainnet));
    when(() => spCubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => spCubit.load()).thenAnswer((_) async {});
    when(() => spCubit.close()).thenAnswer((_) async {});
    when(() => spCubit.reloadAfterBackendChange()).thenAnswer((_) async {});
    when(() => spCubit.scan()).thenAnswer((_) async {});
    when(() => spCubit.revokeWallet()).thenAnswer((_) async => true);
    when(() => settingsCubit.state).thenReturn(
      const SpSettingsState(
        initialized: true,
        form: SpBackendForm(
          network: BitcoinNetwork.mainnet,
          blindbitUrl: 'https://blindbit.pythcoiner.dev',
          electrumUrl: 'ssl://electrum.pythcoiner.dev:50002',
          blindbitStatus: SpConnectionStatus.ok,
          electrumStatus: SpConnectionStatus.ok,
        ),
      ),
    );
    when(() => settingsCubit.stream)
        .thenAnswer((_) => const Stream<SpSettingsState>.empty());
    when(() => settingsCubit.close()).thenAnswer((_) async {});
    when(() => settingsCubit.initFromNetwork(any())).thenAnswer((_) async {});
    when(() => settingsCubit.setNetwork(any())).thenAnswer((_) async {});
    when(() => settingsCubit.setBlindbitUrl(any())).thenReturn(null);
    when(() => settingsCubit.setElectrumUrl(any())).thenReturn(null);
    when(() => settingsCubit.fetchRegtestDefaults()).thenAnswer((_) async {});
    when(() => settingsCubit.saveBackendConfig()).thenAnswer((_) async {});
  });

  testWidgets('renders backend config and wallet management sections', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );
    await tester.pump();

    expect(find.text('Server settings'), findsOneWidget);
    expect(find.text('Wallet management'), findsOneWidget);
    expect(find.text('Network'), findsOneWidget);
    expect(find.text('Blindbit URL'), findsOneWidget);
    expect(find.text('Electrum URL'), findsOneWidget);
    expect(find.text('Open wallet'), findsOneWidget);
    expect(find.text('Coins'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Header validation'), findsOneWidget);
    expect(find.text('Clear scan state'), findsOneWidget);
    expect(find.text('Automatic scanning'), findsOneWidget);
    expect(find.text('Minimum scan amount'), findsOneWidget);
    expect(find.text('Delete Silent Payments wallet'), findsOneWidget);
    // Wallet management rows use the shared settings row widget.
    expect(find.byType(BullSettingsEntryItem), findsNWidgets(8));
  });

  testWidgets('Scan opened from Settings returns to Settings', (tester) async {
    when(() => spCubit.state).thenReturn(
      const SpState(
        network: BitcoinNetwork.mainnet,
        lastScannedHeight: 900000,
        chainTip: 900000,
      ),
    );
    await tester.pumpWidget(
      _buildRouterPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Scan'));
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();

    expect(find.text('Auto scan enabled, synced'), findsOneWidget);
    expect(find.text('Server settings'), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Server settings'), findsOneWidget);
    expect(find.text('Silent Payment Wallet'), findsNothing);
  });

  testWidgets('a new minimum scan amount saves only once confirmed', (
    tester,
  ) async {
    when(() => settingsCubit.saveMinScanAmount(any())).thenAnswer((_) async {});
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );
    await tester.pump();

    await tester.ensureVisible(find.text('Minimum scan amount'));
    await tester.tap(find.text('Minimum scan amount'));
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(input, '5000');
    await tester.pump();
    final confirmation = find.text(
      'Lower amounts let you receive very small Bitcoin payments (dust) but '
      'will take longer. Larger amounts make your wallet scan the blockchain '
      "faster but you won't be able to receive amounts below that.",
    );
    Finder inConfirm(String label) => find.descendant(
      of: find.byType(BullConfirmDialog),
      matching: find.text(label),
    );

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(confirmation, findsOneWidget);
    await tester.tap(inConfirm('Cancel'));
    await tester.pumpAndSettle();
    expect(confirmation, findsNothing);
    expect(tester.widget<TextField>(input).controller?.text, '5000');
    verifyNever(() => settingsCubit.saveMinScanAmount(any()));

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(inConfirm('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    verify(() => settingsCubit.saveMinScanAmount(5000)).called(1);
  });

  testWidgets('network is read-only after wallet creation', (tester) async {
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    // No editable network selector in settings.
    expect(find.byType(BullDropdown<BitcoinNetwork>), findsNothing);
    // The current network is shown read-only.
    expect(find.text(BitcoinNetwork.mainnet.name), findsOneWidget);
    verifyNever(() => settingsCubit.setNetwork(any()));
  });

  testWidgets('regtest renders defaults action', (tester) async {
    when(() => settingsCubit.state).thenReturn(
      const SpSettingsState(
        initialized: true,
        form: SpBackendForm(
          network: BitcoinNetwork.regtest,
          blindbitUrl: 'http://127.0.0.1:8000',
          electrumUrl: 'tcp://127.0.0.1:50001',
        ),
      ),
    );

    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    await tester.tap(find.text('Fetch regtest defaults'));
    await tester.pump();

    verify(() => settingsCubit.fetchRegtestDefaults()).called(1);
  });

  testWidgets('save requires confirmation before calling cubit', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    await tester.tap(find.text('Save server settings'), warnIfMissed: false);
    await tester.pumpAndSettle();

    verifyNever(() => settingsCubit.saveBackendConfig());
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    verify(() => settingsCubit.saveBackendConfig()).called(1);
  });

  testWidgets('empty fields disable save', (tester) async {
    when(() => settingsCubit.state).thenReturn(
      const SpSettingsState(
        initialized: true,
        form: SpBackendForm(
          network: BitcoinNetwork.mainnet,
          blindbitUrl: '',
          electrumUrl: '',
        ),
      ),
    );

    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    await tester.ensureVisible(find.text('Save server settings'));
    await tester.tap(find.text('Save server settings'), warnIfMissed: false);
    await tester.pump();

    verifyNever(() => settingsCubit.saveBackendConfig());
    expect(find.text('Save server settings?'), findsNothing);
  });

  testWidgets('a running revoke disables save', (tester) async {
    // Save recreates the session a revoke is tearing down; the two must not
    // run against it at once.
    when(() => spCubit.state).thenReturn(
      const SpState(network: BitcoinNetwork.mainnet, isRevoking: true),
    );

    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    await tester.ensureVisible(find.text('Save server settings'));
    await tester.tap(find.text('Save server settings'), warnIfMissed: false);
    await tester.pump();

    verifyNever(() => settingsCubit.saveBackendConfig());
    expect(find.text('Save server settings?'), findsNothing);
  });

  testWidgets('a running save disables delete', (tester) async {
    when(() => settingsCubit.state).thenReturn(
      const SpSettingsState(
        initialized: true,
        isSaving: true,
        form: SpBackendForm(
          network: BitcoinNetwork.mainnet,
          blindbitUrl: 'https://blindbit.pythcoiner.dev',
          electrumUrl: 'ssl://electrum.pythcoiner.dev:50002',
          blindbitStatus: SpConnectionStatus.ok,
          electrumStatus: SpConnectionStatus.ok,
        ),
      ),
    );

    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    await tester.ensureVisible(find.text('Delete Silent Payments wallet'));
    await tester.tap(
      find.text('Delete Silent Payments wallet'),
      warnIfMissed: false,
    );
    await tester.pump();

    verifyNever(() => spCubit.revokeWallet());
    expect(find.text('Delete Silent Payments wallet?'), findsNothing);
  });

  testWidgets('delete requires confirmation before revoke', (tester) async {
    await tester.pumpWidget(
      _buildRouterPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Delete Silent Payments wallet'));
    await tester.tap(find.text('Delete Silent Payments wallet'));
    await tester.pumpAndSettle();

    verifyNever(() => spCubit.revokeWallet());
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    verify(() => spCubit.revokeWallet()).called(1);
    expect(find.text('Exit target'), findsOneWidget);
  });

  testWidgets('delete failure stays on settings', (tester) async {
    when(() => spCubit.revokeWallet()).thenAnswer((_) async => false);
    when(() => spCubit.state).thenReturn(
      const SpState(
        network: BitcoinNetwork.mainnet,
        error: SilentUnexpected('delete failed'),
      ),
    );

    await tester.pumpWidget(
      _buildRouterPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Delete Silent Payments wallet'));
    await tester.tap(find.text('Delete Silent Payments wallet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    verify(() => spCubit.revokeWallet()).called(1);
    expect(find.text('Server settings'), findsOneWidget);
    expect(find.text('Exit target'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
