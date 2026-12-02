import '../../fixtures.dart';

import 'package:network/generated/l10n/network_localizations.dart';
import 'package:network/src/tor_settings/ui/widgets/tor_connection_status_card.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bull_tor/tor.dart';

void main() {
  Future<void> pumpCard(
    WidgetTester tester,
    TorConnectionState state, {
    bool external = false,
    VoidCallback? onRetry,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: networkTestTheme(),
        localizationsDelegates: networkTestLocalizationsDelegates,
        supportedLocales: NetworkLocalizations.supportedLocales,
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TorConnectionStatusCard(
              connection: state,
              external: external,
              onRetry: onRetry,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<NetworkLocalizations> english() =>
      NetworkLocalizations.delegate.load(const Locale('en'));

  testWidgets('explains a filtered network while Tor is still trying', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TorConnecting(
        source: TorSource.embedded,
        progress: 0.2,
        diagnostic: TorDiagnostic.filtering,
      ),
    );

    final l10n = await english();
    expect(find.text(l10n.torSettingsStatusCensored), findsOneWidget);
    expect(find.text(l10n.torSettingsDescCensored), findsOneWidget);
  });

  // The case that matters: in `direct` mode nothing falls back to Snowflake, so
  // this failure is the only place the user can learn that the network — not
  // the app — is the problem.
  testWidgets('keeps explaining it after the bootstrap gave up', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapFailure('filtered', TorDiagnostic.filtering),
      ),
    );

    final l10n = await english();
    expect(find.text(l10n.torSettingsStatusCensored), findsOneWidget);
    expect(find.text(l10n.torSettingsDescCensored), findsOneWidget);
  });

  testWidgets('does not claim filtering for an unexplained failure', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapFailure('no directory'),
      ),
    );

    final l10n = await english();
    expect(find.text(l10n.torSettingsStatusCensored), findsNothing);
    // R1 names the failure instead of the bare "Disconnected" verdict.
    expect(find.text(l10n.torSettingsStatusDisconnected), findsNothing);
    expect(find.text(l10n.torSettingsStatusTorNotConnected), findsOneWidget);
  });

  testWidgets('shows the active transport when one is supplied', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: networkTestTheme(),
        localizationsDelegates: networkTestLocalizationsDelegates,
        supportedLocales: NetworkLocalizations.supportedLocales,
        home: Scaffold(
          body: TorConnectionStatusCard(
            connection: TorReady(
              TorRoute(
                source: TorSource.embedded,
                endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 41001),
                evidence: TorReadinessEvidence.embeddedBootstrap,
                transport: TorTransport.snowflake,
              ),
            ),
            routeLabel: 'Active transport: Snowflake',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Active transport: Snowflake'), findsOneWidget);
  });

  // R1 derives the title and the explanation from one cause, so each row pins
  // both lines together: one state in, the exact copy out, and no technical
  // detail from the Tor failure anywhere on the card.
  final causes = [
    _Case(
      name: 'a device with no internet',
      state: const TorConnecting(
        source: TorSource.embedded,
        progress: 0.36,
        diagnostic: TorDiagnostic.offline,
      ),
      title: (l) => l.torSettingsStatusNoInternet,
      description: (l) => l.torSettingsDescNoInternet,
    ),
    _Case(
      name: 'a device clock that Tor cannot trust',
      state: const TorConnecting(
        source: TorSource.embedded,
        progress: 0.36,
        diagnostic: TorDiagnostic.clockSkewed,
      ),
      title: (l) => l.torSettingsStatusClockWrong,
      description: (l) => l.torSettingsDescClockWrong,
    ),
    _Case(
      name: 'a bootstrap timeout',
      state: const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapTimeoutFailure(
          'Not ready for traffic after 0:01:00.000000',
        ),
      ),
      title: (l) => l.torSettingsStatusTorTimedOut,
      description: (l) => l.torSettingsDescTorTimedOut,
      technical: 'Not ready for traffic after',
    ),
    _Case(
      name: 'a local Tor start failure',
      state: const TorUnavailable(
        source: TorSource.embedded,
        failure: TorStorageFailure('SocksPort listener bind failed'),
      ),
      title: (l) => l.torSettingsStatusTorCantStart,
      description: (l) => l.torSettingsDescTorCantStart,
      technical: 'SocksPort listener bind failed',
    ),
    _Case(
      name: 'an unexpected Tor failure without inventing a stop',
      state: const TorUnavailable(
        source: TorSource.embedded,
        failure: TorUnexpectedFailure('Embedded Tor did not become ready'),
      ),
      title: (l) => l.torSettingsStatusTorNotConnected,
      description: (l) => l.torSettingsDescTorNotConnected,
      technical: 'Embedded Tor did not become ready',
    ),
    _Case(
      name: 'a failure with no specific cause',
      state: const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapFailure('SocksPort listener did not come up'),
      ),
      title: (l) => l.torSettingsStatusTorNotConnected,
      description: (l) => l.torSettingsDescTorNotConnected,
      technical: 'SocksPort listener did not come up',
    ),
    // Unchanged on purpose: these two explanations predate R1 and must not be
    // replaced by the new causes.
    _Case(
      name: 'a network that blocks Tor',
      state: const TorConnecting(
        source: TorSource.embedded,
        progress: 0.36,
        diagnostic: TorDiagnostic.cantReachTor,
      ),
      title: (l) => l.torSettingsStatusCensored,
      description: (l) => l.torSettingsDescCensored,
    ),
    _Case(
      name: 'a network with no internet access or a Tor block',
      state: const TorConnecting(
        source: TorSource.embedded,
        progress: 0.36,
        diagnostic: TorDiagnostic.noInternetOrBlocked,
      ),
      title: (l) => l.torSettingsStatusNoInternetOrBlocked,
      description: (l) => l.torSettingsDescNoInternetOrBlocked,
    ),
  ];

  for (final cause in causes) {
    testWidgets('names ${cause.name}', (tester) async {
      final l10n = await english();
      await pumpCard(tester, cause.state);

      expect(find.text(cause.title(l10n)), findsOneWidget);
      expect(find.text(cause.description(l10n)), findsOneWidget);
      // Nothing the user cannot act on: the failure's own log message never
      // reaches the card.
      if (cause.technical case final technical?) {
        expect(find.textContaining(technical), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });
  }

  // A diagnostic outranks the progress percentage, so the card explains why
  // rather than how far Tor got. The percentage itself is untouched for the
  // plain connecting states below.
  testWidgets('prefers the cause over the progress percentage', (tester) async {
    final l10n = await english();

    for (final state in const [
      TorConnecting(
        source: TorSource.embedded,
        progress: 0.36,
        diagnostic: TorDiagnostic.offline,
      ),
      TorConnecting(
        source: TorSource.embedded,
        progress: 0.36,
        diagnostic: TorDiagnostic.clockSkewed,
      ),
    ]) {
      await pumpCard(tester, state);
      expect(find.text(l10n.torSettingsBootstrapProgress(36)), findsNothing);
    }
  });

  testWidgets('keeps showing bootstrap progress while connecting', (
    tester,
  ) async {
    await pumpCard(
      tester,
      const TorConnecting(source: TorSource.embedded, progress: 0.42),
    );

    final l10n = await english();
    expect(find.text(l10n.torSettingsBootstrapProgress(42)), findsOneWidget);
    expect(find.text(l10n.torSettingsDescConnecting), findsOneWidget);
  });

  testWidgets('wraps the longest explanation on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpCard(
      tester,
      const TorConnecting(
        source: TorSource.embedded,
        progress: 0.36,
        diagnostic: TorDiagnostic.clockSkewed,
      ),
    );

    final l10n = await english();
    expect(find.text(l10n.torSettingsDescClockWrong), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // The only control this card offers is the retry button of the external
  // proxy card; it must stay a 48 dp target and keep working.
  testWidgets('keeps the retry button tappable at 48 dp', (tester) async {
    var retries = 0;
    await pumpCard(
      tester,
      const TorUnavailable(
        source: TorSource.external,
        failure: TorExternalProxyUnavailableFailure('127.0.0.1:9050 refused'),
      ),
      external: true,
      onRetry: () => retries++,
    );

    final l10n = await english();
    final retry = find.widgetWithText(BullButton, l10n.torSettingsRetry);
    expect(retry, findsOneWidget);
    expect(find.textContaining('refused'), findsNothing);

    final size = tester.getSize(retry);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));

    await tester.tap(retry);
    expect(retries, 1);
  });
}

/// One card state and the copy R1 expects for it.
final class _Case {
  final String name;
  final TorConnectionState state;
  final String Function(NetworkLocalizations) title;
  final String Function(NetworkLocalizations) description;

  /// A fragment of the failure's `logMessage`, which must never be rendered.
  final String? technical;

  const _Case({
    required this.name,
    required this.state,
    required this.title,
    required this.description,
    this.technical,
  });
}
