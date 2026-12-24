import '../fixtures.dart';

import 'package:network_pages/network_pages.dart' show TorConnectionStatus;
import 'package:network/generated/l10n/network_localizations.dart';
import 'package:network/src/tor_settings/presentation/tor_settings_cubit.dart';
import 'package:network/src/tor_settings/widgets/tor_proxy_widget.dart';
import 'package:bull_tor/tor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockTorSettingsCubit extends Mock implements TorSettingsCubit {}

void main() {
  Future<_MockTorSettingsCubit> pumpWidgetWithState(
    WidgetTester tester,
    TorSettingsState state,
  ) async {
    final cubit = _MockTorSettingsCubit();
    when(() => cubit.state).thenReturn(state);
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.checkConnectionStatus()).thenAnswer((_) async {});
    when(() => cubit.startEmbeddedTor()).thenAnswer((_) async {});
    when(() => cubit.updateTransportMode(any())).thenAnswer((_) async {});
    when(
      () => cubit.updateTorSettings(
        useTorProxy: any(named: 'useTorProxy'),
        torProxyPort: any(named: 'torProxyPort'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      MaterialApp(
        theme: networkTestTheme(),
        localizationsDelegates: networkTestLocalizationsDelegates,
        supportedLocales: NetworkLocalizations.supportedLocales,
        home: Scaffold(
          body: BlocProvider<TorSettingsCubit>.value(
            value: cubit,
            child: const SingleChildScrollView(child: TorProxyWidget()),
          ),
        ),
      ),
    );
    await tester.pump();
    return cubit;
  }

  setUpAll(() => registerFallbackValue(TorTransportMode.automatic));

  testWidgets('offers Connect when embedded Tor has not started', (
    tester,
  ) async {
    final cubit = await pumpWidgetWithState(tester, const TorSettingsState());
    expect(find.text('CONNECT'), findsOneWidget);
    await tester.tap(find.text('CONNECT'));
    verify(cubit.startEmbeddedTor).called(1);
  });

  testWidgets('shows the selected embedded source when both sources fail', (
    tester,
  ) async {
    await pumpWidgetWithState(
      tester,
      const TorSettingsState(
        embeddedConnection: TorUnavailable(
          source: TorSource.embedded,
          failure: TorStorageFailure(),
        ),
        externalProxyAttempt: TorUnavailable(
          source: TorSource.external,
          failure: TorExternalProxyUnavailableFailure(),
        ),
        externalProxyAttemptPort: 9150,
      ),
    );
    final loc = await NetworkLocalizations.delegate.load(const Locale('en'));
    expect(find.text(loc.torSettingsStatusTorCantStart), findsOneWidget);
    expect(find.text(loc.torSettingsExternalProxyUnavailable), findsNothing);

    final cubit = await pumpWidgetWithState(
      tester,
      const TorSettingsState(
        useTorProxy: true,
        embeddedConnection: TorUnavailable(
          source: TorSource.embedded,
          failure: TorStorageFailure(),
        ),
        connection: TorUnavailable(
          source: TorSource.external,
          failure: TorExternalProxyUnavailableFailure(),
        ),
      ),
    );
    expect(find.text(loc.torSettingsStatusTorCantStart), findsNothing);
    expect(find.text(loc.torSettingsExternalProxyUnavailable), findsOneWidget);
    await tester.tap(find.text('RETRY'));
    verify(cubit.checkConnectionStatus).called(1);
  });

  testWidgets('advises trying Snowflake only in Direct mode', (tester) async {
    for (final mode in TorTransportMode.values) {
      await pumpWidgetWithState(
        tester,
        TorSettingsState(
          transportMode: mode,
          embeddedConnection: const TorUnavailable(
            source: TorSource.embedded,
            failure: TorBootstrapFailure('filtered', TorDiagnostic.filtering),
          ),
        ),
      );
      expect(
        find.textContaining('Try Snowflake in Advanced.'),
        mode == TorTransportMode.direct ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('shows only the reachable external proxy when it is selected', (
    tester,
  ) async {
    final state = TorSettingsState(
      useTorProxy: true,
      connection: TorReady(
        TorRoute(
          source: TorSource.external,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
          evidence: TorReadinessEvidence.externalSocksHandshake,
        ),
      ),
    );
    await pumpWidgetWithState(tester, state);

    final l10n = await NetworkLocalizations.delegate.load(const Locale('en'));
    expect(
      find.text(l10n.torSettingsConnectionStatus.toUpperCase()),
      findsOneWidget,
    );
    expect(find.text(l10n.torSettingsStatusUnknown), findsNothing);
    expect(find.text(l10n.torSettingsStatusConnected), findsNothing);
    expect(find.text(l10n.torSettingsEmbeddedTitle), findsNothing);
    expect(find.text(l10n.torSettingsTransportMode), findsNothing);
    expect(find.text(l10n.torSettingsExternalProxyTitle), findsOneWidget);
    expect(find.text(l10n.torSettingsExternalProxyReachable), findsOneWidget);
    expect(find.text('RETRY'), findsNothing);
    expect(
      find.text('Orbot · ${l10n.torSettingsPortDisplay(9050)}'),
      findsOneWidget,
    );
  });

  testWidgets(
    'shows only a failed replacement while keeping the active proxy',
    (tester) async {
      final state = TorSettingsState(
        useTorProxy: true,
        connection: TorReady(
          TorRoute(
            source: TorSource.external,
            endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
            evidence: TorReadinessEvidence.externalSocksHandshake,
          ),
        ),
        externalProxyAttempt: const TorUnavailable(
          source: TorSource.external,
          failure: TorExternalProxyUnavailableFailure(),
        ),
        externalProxyAttemptPort: 9051,
      );
      final cubit = await pumpWidgetWithState(tester, state);

      final l10n = await NetworkLocalizations.delegate.load(const Locale('en'));
      expect(
        find.text(l10n.torSettingsExternalProxyUnavailable),
        findsOneWidget,
      );
      expect(find.text(l10n.torSettingsExternalProxyReachable), findsNothing);
      expect(
        find.textContaining(
          l10n.torSettingsProxyAttemptWithActivePort(9051, 9050),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('RETRY'));
      verify(
        () => cubit.updateTorSettings(useTorProxy: true, torProxyPort: 9051),
      ).called(1);
    },
  );

  testWidgets('keeps the embedded status when the external proxy is disabled', (
    tester,
  ) async {
    final state = TorSettingsState(
      embeddedConnection: TorReady(
        TorRoute(
          source: TorSource.embedded,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 41001),
          evidence: TorReadinessEvidence.embeddedBootstrap,
          transport: TorTransport.direct,
        ),
      ),
    );
    await pumpWidgetWithState(tester, state);

    final l10n = await NetworkLocalizations.delegate.load(const Locale('en'));
    expect(
      find.text(l10n.torSettingsConnectionStatus.toUpperCase()),
      findsOneWidget,
    );
    expect(find.text(l10n.torSettingsStatusConnected), findsOneWidget);
    expect(find.byType(TorConnectionStatus), findsOneWidget);
    expect(find.text('Active transport: Direct'), findsOneWidget);
    expect(find.text(l10n.torSettingsExternalProxyReachable), findsNothing);
    expect(find.text(l10n.torSettingsTransportMode), findsOneWidget);
    expect(
      find.textContaining(l10n.torSettingsPortDisplay(9050)),
      findsOneWidget,
    );
    expect(find.text('CONNECT'), findsNothing);
    expect(find.text('RETRY'), findsNothing);
  });

  testWidgets('verifies an unchecked selected external proxy', (tester) async {
    final cubit = await pumpWidgetWithState(
      tester,
      const TorSettingsState(useTorProxy: true),
    );

    await tester.tap(find.text('VERIFY'));
    verify(() => cubit.checkConnectionStatus()).called(1);
  });

  testWidgets('retries a failed external activation', (tester) async {
    final cubit = await pumpWidgetWithState(
      tester,
      TorSettingsState(
        embeddedConnection: TorReady(
          TorRoute(
            source: TorSource.embedded,
            endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
            evidence: TorReadinessEvidence.embeddedBootstrap,
            transport: TorTransport.direct,
          ),
        ),
        externalProxyAttempt: const TorUnavailable(
          source: TorSource.external,
          failure: TorExternalProxyUnavailableFailure(),
        ),
        externalProxyAttemptPort: 9150,
      ),
    );

    final l10n = await NetworkLocalizations.delegate.load(const Locale('en'));
    expect(
      find.textContaining(l10n.torSettingsProxyAttemptPort(9150)),
      findsOneWidget,
    );
    await tester.tap(find.text(l10n.torSettingsExternalProxyTitle));
    await tester.pumpAndSettle();
    expect(find.text('9150'), findsOneWidget);
    await tester.tap(find.byTooltip('Close').hitTestable());
    await tester.pumpAndSettle();
    verifyNever(
      () => cubit.updateTorSettings(useTorProxy: true, torProxyPort: 9150),
    );
    await tester.tap(find.text('RETRY ORBOT'));
    verify(() => cubit.updateTorSettings(useTorProxy: true, torProxyPort: 9150))
        .called(1);
  });

  testWidgets('does not call a kept proxy port active without readiness', (
    tester,
  ) async {
    await pumpWidgetWithState(
      tester,
      const TorSettingsState(
        useTorProxy: true,
        externalProxyAttempt: TorUnavailable(
          source: TorSource.external,
          failure: TorExternalProxyUnavailableFailure(),
        ),
        externalProxyAttemptPort: 9150,
      ),
    );
    final loc = await NetworkLocalizations.delegate.load(const Locale('en'));
    expect(
      find.textContaining(loc.torSettingsProxyAttemptPort(9150)),
      findsOneWidget,
    );
    expect(
      find.textContaining(loc.torSettingsProxyKeptPort(9050)),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        loc.torSettingsProxyAttemptWithActivePort(9150, 9050),
      ),
      findsNothing,
    );
  });

  testWidgets('offers no action while connecting and shows the transport', (
    tester,
  ) async {
    await pumpWidgetWithState(
      tester,
      const TorSettingsState(
        embeddedConnection: TorConnecting(
          source: TorSource.embedded,
          progress: .42,
          transport: TorTransport.direct,
        ),
      ),
    );
    final loc = await NetworkLocalizations.delegate.load(const Locale('en'));
    expect(find.text(loc.torSettingsBootstrapProgress(42)), findsOneWidget);
    expect(
      find.text(loc.torSettingsActiveTransport(loc.torSettingsModeDirect)),
      findsOneWidget,
    );
    expect(find.text('CONNECT'), findsNothing);
    expect(find.text('RETRY'), findsNothing);
  });

  testWidgets('retries embedded Tor after failure', (tester) async {
    final cubit = await pumpWidgetWithState(
      tester,
      const TorSettingsState(
        embeddedConnection: TorUnavailable(
          source: TorSource.embedded,
          failure: TorStorageFailure(),
        ),
      ),
    );
    await tester.tap(find.text('RETRY'));
    verify(cubit.startEmbeddedTor).called(1);
  });

  testWidgets('shows all transport subtitles and marks Automatic recommended', (
    tester,
  ) async {
    final cubit = await pumpWidgetWithState(tester, const TorSettingsState());
    final loc = await NetworkLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.text(loc.torSettingsTransportMode));
    await tester.pumpAndSettle();
    for (final text in [
      loc.torSettingsModeRecommended,
      loc.torSettingsModeAutomaticDescription,
      loc.torSettingsModeDirectDescription,
      loc.torSettingsModeSnowflakeDescription,
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    await tester.tap(find.text(loc.torSettingsModeSnowflake));
    await tester.pumpAndSettle();
    verify(() => cubit.updateTransportMode(TorTransportMode.snowflake))
        .called(1);
  });

  testWidgets('validates the port, commits on Save, and cancels a draft', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 840);
    addTearDown(tester.view.reset);
    final cubit = await pumpWidgetWithState(tester, const TorSettingsState());
    final loc = await NetworkLocalizations.delegate.load(const Locale('en'));
    final proxy = find.text(loc.torSettingsExternalProxyTitle).hitTestable();
    final port = find.text(loc.torSettingsProxyPort).hitTestable();
    final save = find.text('SAVE').hitTestable();
    final input = find.byType(TextFormField);

    await tester.tap(proxy);
    await tester.pumpAndSettle();
    await tester.tap(port);
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(input).controller?.text, '9050');
    final saveBottom = tester.getBottomLeft(save).dy;
    for (final inset in [80.0, 160.0, 300.0, 160.0, 80.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump();
      expect(tester.getBottomLeft(save).dy, saveBottom - inset);
      expect(tester.testTextInput.isVisible, isTrue);
    }
    for (final invalid in ['', '0', '65536']) {
      await tester.enterText(input, invalid);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        find.text(
          invalid.isEmpty
              ? loc.torSettingsPortValidationEmpty
              : loc.torSettingsPortValidationRange,
        ),
        findsOneWidget,
      );
    }

    await tester.enterText(input, '91a50');
    expect(tester.widget<TextFormField>(input).controller?.text, '9150');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('9150'), findsOneWidget);
    verifyNever(
      () => cubit.updateTorSettings(useTorProxy: false, torProxyPort: 9150),
    );

    await tester.tap(port);
    await tester.pumpAndSettle();
    await tester.enterText(input, '65535');
    await tester.tap(find.byTooltip('Close').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('9150'), findsOneWidget);
    await tester.tap(find.text('Orbot').hitTestable());
    await tester.tap(save);
    await tester.pumpAndSettle();
    verify(() => cubit.updateTorSettings(useTorProxy: true, torProxyPort: 9150))
        .called(1);
  });

  testWidgets('opens Orbot information without checking installed apps', (
    tester,
  ) async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    await pumpWidgetWithState(tester, const TorSettingsState());
    await tester.tap(find.text('External proxy (Orbot)'));
    await tester.pumpAndSettle();
    expect(
      find.text('Orbot’s VPN mode can route all app traffic through Tor.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Learn about Orbot'));
    await tester.pump();

    expect(calls, hasLength(1));
    expect(calls.single.method, 'launch');
    expect((calls.single.arguments as Map)['url'], 'https://orbot.app/');
  });

  testWidgets('shows a local snackbar when the Orbot link cannot open', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => false);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    await pumpWidgetWithState(tester, const TorSettingsState());
    await tester.tap(find.text('External proxy (Orbot)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Learn about Orbot'));
    await tester.pump();

    expect(find.text('Unable to open the Orbot website.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });
}
