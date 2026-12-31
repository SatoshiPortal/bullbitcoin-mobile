import 'package:silent_pages/silent_pages.dart'
    show SilentLocalizations, SpServerSheet;
import 'package:bull_ui/testing.dart';
import 'package:silent/src/presentation/sp_backend_form.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_connection_status.dart';
import 'package:silent/src/presentation/sp_settings_cubit.dart';
import 'package:silent/src/presentation/sp_settings_state.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/sp_router.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/views/sp_settings_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullDropdown, BullUiLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

// Stands in for the wallet home the composition root injects.
const _exitPath = '/exit-target';

class _MockSpCubit extends Mock implements SpCubit {}

class _MockSpSettingsCubit extends Mock implements SpSettingsCubit {}

Widget _buildPage({
  required SpCubit spCubit,
  required SpSettingsCubit settingsCubit,
}) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    SilentLocalizations.delegate,
    BullUiLocalizations.delegate,
    ...SilentLocalizations.localizationsDelegates,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  home: MultiBlocProvider(
    providers: [
      BlocProvider<SpCubit>.value(value: spCubit),
      BlocProvider<SpSettingsCubit>.value(value: settingsCubit),
    ],
    child: const SpSettingsView(exitRedirectPath: _exitPath),
  ),
);

Widget _buildRouterPage({
  required SpCubit spCubit,
  required SpSettingsCubit settingsCubit,
}) {
  final router = GoRouter(
    initialLocation: SpRoute.spSettings.path,
    routes: [
      GoRoute(
        name: SpRoute.spSettings.name,
        path: SpRoute.spSettings.path,
        builder: (context, state) => MultiBlocProvider(
          providers: [
            BlocProvider<SpCubit>.value(value: spCubit),
            BlocProvider<SpSettingsCubit>.value(value: settingsCubit),
          ],
          child: const SpSettingsView(exitRedirectPath: _exitPath),
        ),
      ),
      GoRoute(
        path: _exitPath,
        builder: (context, state) => const Scaffold(body: Text('Exit target')),
      ),
    ],
  );
  return MaterialApp.router(
    theme: ThemeData(extensions: testBullExtensions),
    routerConfig: router,
    localizationsDelegates: const [
      SilentLocalizations.delegate,
      BullUiLocalizations.delegate,
      ...SilentLocalizations.localizationsDelegates,
    ],
    supportedLocales: SilentLocalizations.supportedLocales,
  );
}

final _save = find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == 'Save',
);

Future<void> _openServers(WidgetTester tester) async {
  await tester.tap(find.text('Server settings'));
  await tester.pumpAndSettle();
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
    when(() => settingsCubit.initFromNetwork(any())).thenAnswer((_) async {});
    when(() => settingsCubit.setNetwork(any())).thenAnswer((_) async {});
    when(() => settingsCubit.setBlindbitUrl(any())).thenReturn(null);
    when(() => settingsCubit.setElectrumUrl(any())).thenReturn(null);
    when(() => settingsCubit.fetchRegtestDefaults()).thenAnswer((_) async {});
    when(() => settingsCubit.saveBackendConfig()).thenAnswer((_) async {});
  });

  testWidgets('renders one list of settings rows with delete at the foot', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );
    await tester.pump();

    for (final label in [
      'Server settings',
      'Blindbit and Electrum',
      'Minimum scan amount',
      'Automatic scanning',
      'Scan',
      'Header validation',
      'Clear scan state',
      'Notifications (debug)',
      'Delete Silent Payments wallet',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    // The server fields live in the sheet, not on the page.
    expect(find.text('Blindbit URL'), findsNothing);
  });

  testWidgets('the server sheet holds the network and both URLs', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );
    await _openServers(tester);

    expect(find.text('Network'), findsOneWidget);
    expect(find.text('Blindbit URL'), findsOneWidget);
    expect(find.text('Electrum URL'), findsOneWidget);
  });

  testWidgets('network is read-only after wallet creation', (tester) async {
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    await _openServers(tester);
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

    await _openServers(tester);
    await tester.tap(find.text('FETCH REGTEST DEFAULTS'));
    await tester.pump();

    verify(() => settingsCubit.fetchRegtestDefaults()).called(1);
  });

  testWidgets('save requires confirmation before calling cubit', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildPage(spCubit: spCubit, settingsCubit: settingsCubit),
    );

    await _openServers(tester);
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.text('Save server settings?'), findsOneWidget);

    verifyNever(() => settingsCubit.saveBackendConfig());
    await tester.tap(find.text('SAVE').last);
    await tester.pumpAndSettle();

    verify(() => settingsCubit.saveBackendConfig()).called(1);
    // The mocked save changes nothing, as when the servers are unchanged: the
    // sheet still closes, since the save ended without an error.
    expect(find.byType(SpServerSheet), findsNothing);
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

    await _openServers(tester);
    await tester.ensureVisible(_save);
    await tester.tap(_save, warnIfMissed: false);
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

    await _openServers(tester);
    await tester.ensureVisible(_save);
    await tester.tap(_save, warnIfMissed: false);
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
    await tester.tap(find.text('DELETE'));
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
    await tester.tap(find.text('DELETE'));
    await tester.pumpAndSettle();

    verify(() => spCubit.revokeWallet()).called(1);
    expect(find.text('Server settings'), findsOneWidget);
    expect(find.text('Exit target'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
