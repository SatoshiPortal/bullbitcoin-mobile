import 'dart:async';
import 'dart:ui' show ImageByteFormat;

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:bull_recoverbull/generated/l10n/recoverbull_localizations.dart';
import 'package:bull_recoverbull/src/domain/repositories/attempt_monitoring_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/backup_metadata_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/google_drive_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_repository.dart';
import 'package:bull_recoverbull/src/domain/repositories/key_server_session_repository.dart';
import 'package:file_system/file_system.dart';
import 'package:bull_recoverbull/src/domain/repositories/vault_repository.dart';
import 'package:bull_recoverbull/src/domain/usecases/complete_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_and_store_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/create_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/delete_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/export_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/fetch_vault_key_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/list_drive_vaults_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_backup_settings_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/manage_vault_session_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/open_key_server_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/pick_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/read_drive_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/restore_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/save_vault_usecase.dart';
import 'package:bull_recoverbull/src/domain/usecases/test_vault_usecase.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_cubit.dart';
import 'package:bull_recoverbull/src/presentation/vault_flow_presentation.dart';
import 'package:bull_recoverbull/src/ui/pages/connecting_page.dart';
import 'package:bull_recoverbull/src/ui/pages/password_input_page.dart';
import 'package:bull_recoverbull/src/ui/pages/server_confirmation_page.dart';
import 'package:bull_recoverbull/src/ui/pages/vault_provider_selection_page.dart';
import 'package:bull_recoverbull/src/ui/recoverbull_flow_navigator.dart';
import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullConnectionPose,
        BullConnectionRoute,
        BullConnectionStepState,
        BullRecoverBullConnection,
        BullThemeX,
        BullToolButton;
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/semantics.dart' show SemanticsFlag;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _filtered = 'Connection appears filtered';

void main() {
  late StreamController<TorConnectionState> tor;
  late _Sessions sessions;
  late VaultFlowPresentation presentation;
  late int torSettingsOpened;
  var snowflakeAvailable = true;

  // Built inside each test: a cubit created in setUp would deliver its
  // states outside the widget test's fake async zone.
  void build({bool consent = true, RecoverBullFailure? settingsFailure}) {
    tor = StreamController<TorConnectionState>.broadcast(sync: true);
    sessions = _Sessions();
    torSettingsOpened = 0;
    final metadata = _Metadata(consent: consent);
    final monitoring = _Monitoring();
    final complete = CompleteVaultUsecase(
      TestVaultUsecase(_Vaults(), _Wallets()),
      RestoreVaultUsecase(_Vaults(), _Wallets()),
      null,
      null,
    );
    final fetch = FetchVaultKeyUsecase(monitoring);
    presentation = VaultFlowPresentation(
      VaultFlowCubit(
        ManageBackupSettingsUsecase(
          settingsFailure == null ? metadata : null,
          settingsFailure ?? const RecoverBullStorageFullFailure(),
        ),
        (
          pick: PickVaultUsecase(_Files()),
          list: ListDriveVaultsUsecase(_Drive()),
          select: ReadDriveVaultUsecase(_Drive()),
          delete: DeleteDriveVaultUsecase(_Drive()),
          export: ExportDriveVaultUsecase(_Files(), _Drive()),
        ),
        ManageVaultSessionUsecase(
          metadata,
          OpenKeyServerUsecase(metadata, sessions),
          fetch,
          CreateAndStoreVaultUsecase(
            CreateVaultUsecase(_Vaults(), _Wallets()),
            SaveVaultUsecase(_Files(), _Drive()),
            metadata,
            monitoring,
            fetch,
          ),
          complete,
        ),
        complete,
        unavailable: const RecoverBullStorageFullFailure(),
        tor: tor.stream,
        snowflakeAvailable: () => snowflakeAvailable,
      ),
      const Ok(BitcoinNetwork.testnet),
      null,
    );
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    RecoverBullFlow flow = RecoverBullFlow.secureVault,
    bool reduced = false,
    bool consent = true,
    bool alreadyOnline = false,
    bool viaNestedPush = false,
    bool throughFlowNavigator = false,
    bool muteTicker = false,
    RecoverBullFailure? settingsFailure,
    TextScaler? textScaler,
    Locale? locale,
    Size size = const Size(1080, 2340),
    double pixelRatio = 2.75,
  }) async {
    build(consent: consent, settingsFailure: settingsFailure);
    if (alreadyOnline) {
      final server = _HangingServer();
      sessions.pending.complete(Ok(server));
      server.answer.complete(const Ok(null));
      unawaited(presentation.cubit.connect());
      await tester.pump();
    }
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = pixelRatio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        locale: locale,
        localizationsDelegates: RecoverBullFeature.localizationsDelegates,
        supportedLocales: RecoverBullLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduced, textScaler: textScaler),
          child: TickerMode(
            enabled: !muteTicker,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        home: Builder(
          builder: (context) => throughFlowNavigator
              ? RecoverBullFlowNavigator(
                  flow: flow,
                  presentation: () async => presentation,
                  copiedMessage: 'Copied',
                  onTestVault: () {},
                  onFinished: () {},
                )
              : RecoverBullFlowHost(
                  flow: flow,
                  presentation: presentation,
                  page: viaNestedPush
                      ? Builder(
                          builder: (context) => Scaffold(
                            body: TextButton(
                              onPressed: () => unawaited(
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const ConnectingPage(),
                                  ),
                                ),
                              ),
                              child: const Text('Start connection'),
                            ),
                          ),
                        )
                      : const ConnectingPage(),
                  copiedMessage: 'Copied',
                  onTestVault: () {},
                  onFinished: () {},
                  routeIsCurrent: ModalRoute.isCurrentOf(context) ?? true,
                  onOpenTorSettings: () => torSettingsOpened++,
                ),
        ),
      ),
    );
    await tester.pump();
    if (viaNestedPush) {
      await tester.tap(find.text('Start connection'));
      await tester.pumpAndSettle();
    }
  }

  bool barDisabled(WidgetTester tester, String label) => tester
      .widget<BullToolButton>(find.widgetWithText(BullToolButton, label))
      .disabled;

  BullRecoverBullConnection scene(WidgetTester tester) =>
      tester.widget(find.byType(BullRecoverBullConnection));

  Future<void> completeProbe(WidgetTester tester) async {
    final server = _HangingServer();
    sessions.pending.complete(Ok(server));
    await tester.pump();
    await tester.pump();
    expect(scene(tester).pose, BullConnectionPose.probing);
    server.answer.complete(const Ok(null));
    await tester.pump();
  }

  /// Tor fails, and the probe fails with it: only the Tor cause is left to
  /// explain the screen.
  Future<void> pumpTorFailure(WidgetTester tester, TorFailure failure) async {
    await pumpPage(tester);
    tor.add(TorUnavailable(source: TorSource.embedded, failure: failure));
    sessions.pending.complete(
      const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    if (!sessions.pending.isCompleted) {
      sessions.pending.complete(
        const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
      );
    }
    await tester.pump();
  }

  testWidgets('a network blocking Tor is announced as filtering, not offline', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      const TorConnecting(
        source: TorSource.embedded,
        transport: TorTransport.direct,
        diagnostic: TorDiagnostic.cantReachTor,
      ),
    );
    await tester.pump(const Duration(seconds: 6));

    expect(find.text(_filtered), findsOneWidget);
    expect(scene(tester).steps.first.state, BullConnectionStepState.held);
    expect(
      find.text('There seems to be no internet connection.'),
      findsNothing,
    );
    expect(barDisabled(tester, 'New route'), isTrue);
    await leave(tester);
  });

  testWidgets('the switch to Snowflake is announced and given time', (
    tester,
  ) async {
    await pumpPage(tester);
    tor
      ..add(
        const TorConnecting(
          source: TorSource.embedded,
          transport: TorTransport.direct,
          diagnostic: TorDiagnostic.cantReachTor,
        ),
      )
      ..add(
        const TorConnecting(
          source: TorSource.embedded,
          transport: TorTransport.snowflake,
          circumvention: true,
        ),
      );
    await tester.pump();

    expect(find.text('Active transport: Snowflake'), findsOneWidget);
    expect(scene(tester).route, BullConnectionRoute.snowflake);
    expect(find.text(_filtered), findsOneWidget);

    // Snowflake reports transient blockages while it bootstraps.
    tor.add(
      const TorConnecting(
        source: TorSource.embedded,
        transport: TorTransport.snowflake,
        diagnostic: TorDiagnostic.cantBootstrap,
        circumvention: true,
      ),
    );
    await tester.pump(const Duration(seconds: 6));

    expect(barDisabled(tester, 'New route'), isTrue);
    expect(find.text('Active transport: Snowflake'), findsOneWidget);
    await leave(tester);
  });

  testWidgets(
    'a typed failure after filtering keeps the context and restarts Tor',
    (tester) async {
      await pumpPage(tester);
      tor
        ..add(
          const TorConnecting(
            source: TorSource.embedded,
            transport: TorTransport.direct,
            diagnostic: TorDiagnostic.cantReachTor,
          ),
        )
        ..add(
          const TorConnecting(
            source: TorSource.embedded,
            transport: TorTransport.snowflake,
            circumvention: true,
          ),
        );
      await tester.pump();
      tor.add(
        const TorUnavailable(
          source: TorSource.embedded,
          failure: TorBootstrapFailure('stalled', TorDiagnostic.cantBootstrap),
        ),
      );
      sessions.pending.complete(
        const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text(_filtered), findsOneWidget);
      expect(
        find.text('Tor could not connect right now. Please try again.'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Tor Settings'));
      expect(torSettingsOpened, 1);

      sessions.pending = Completer();
      await tester.tap(find.widgetWithText(BullToolButton, 'New route'));
      await tester.pump();
      expect(sessions.restarts, [false, true]);
      await leave(tester);
    },
  );

  testWidgets('a network Tor cannot get through is not called censored', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      const TorConnecting(
        source: TorSource.embedded,
        transport: TorTransport.direct,
        diagnostic: TorDiagnostic.noInternetOrBlocked,
      ),
    );
    await tester.pump(const Duration(seconds: 6));

    expect(find.text('No internet or censored network'), findsOneWidget);
    expect(find.text(_filtered), findsNothing);
    await leave(tester);
  });

  testWidgets('a Tor failure offers Snowflake next to New route', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapFailure('stalled', TorDiagnostic.cantBootstrap),
      ),
    );
    sessions.pending.complete(
      const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
    );
    await tester.pump();
    await tester.pump();

    expect(barDisabled(tester, 'New route'), isFalse);
    sessions.pending = Completer();
    await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
    await tester.pump();
    expect(sessions.snowflake, [false, true]);
    expect(scene(tester).route, BullConnectionRoute.neutral);
    await leave(tester);
  });

  // R1: a timeout, a local start failure and an unexpected stop ask for
  // different reactions, so each names itself instead of one catch-all.
  const genericFailure = 'Tor could not connect right now. Please try again.';

  testWidgets('a Tor timeout names the timeout and offers the usual actions', (
    tester,
  ) async {
    await pumpTorFailure(
      tester,
      const TorBootstrapTimeoutFailure(
        'Not ready for traffic after 0:01:00.000000',
      ),
    );

    expect(
      find.text(
        'Tor did not finish connecting in time. The network may be blocking Tor, or be too slow.',
      ),
      findsOneWidget,
    );
    expect(find.text(genericFailure), findsNothing);
    expect(find.textContaining('Not ready for traffic'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(barDisabled(tester, 'New route'), isFalse);
    expect(barDisabled(tester, 'Snowflake'), isFalse);
    expect(find.byTooltip('Tor Settings'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a local Tor start failure points at the device', (tester) async {
    await pumpTorFailure(
      tester,
      const TorStorageFailure('SocksPort listener bind failed'),
    );

    expect(
      find.text(
        'Tor could not start on this device, which is not a network problem. Restart Bull and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text(genericFailure), findsNothing);
    expect(find.textContaining('SocksPort listener bind failed'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Tor Settings'));
    expect(torSettingsOpened, 1);
    await leave(tester);
  });

  testWidgets('an unexpected Tor failure does not invent a stop', (
    tester,
  ) async {
    await pumpTorFailure(
      tester,
      const TorUnexpectedFailure('Embedded Tor did not become ready'),
    );

    expect(find.text(genericFailure), findsOneWidget);
    expect(find.text('Tor stopped unexpectedly. Try again.'), findsNothing);
    expect(
      find.textContaining('Embedded Tor did not become ready'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    expect(barDisabled(tester, 'New route'), isFalse);
    await leave(tester);
  });

  testWidgets('an explicit transport mode is not overridden with Snowflake', (
    tester,
  ) async {
    snowflakeAvailable = false;
    addTearDown(() => snowflakeAvailable = true);
    await pumpPage(tester);
    tor.add(
      const TorUnavailable(
        source: TorSource.embedded,
        failure: TorBootstrapFailure('stalled', TorDiagnostic.cantBootstrap),
      ),
    );
    sessions.pending.complete(
      const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
    );
    await tester.pump();
    await tester.pump();

    expect(barDisabled(tester, 'New route'), isFalse);
    expect(barDisabled(tester, 'Snowflake'), isTrue);
    await leave(tester);
  });

  testWidgets('a server failure names its cause under the message', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      TorReady(
        TorRoute(
          source: TorSource.embedded,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9150),
          evidence: TorReadinessEvidence.embeddedBootstrap,
          transport: TorTransport.direct,
        ),
      ),
    );
    sessions.pending.complete(
      const Err(
        KeyServerFailure(
          KeyServerFailureKind.unavailable,
          cause: KeyServerUnreachableCause.proxyGone,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('The Tor connection stopped responding.'), findsOneWidget);
    expect(find.text('Tor: session closed'), findsOneWidget);

    // With Tor ready, a new route opens a new session without restarting Tor.
    sessions.pending = Completer();
    await tester.tap(find.widgetWithText(BullToolButton, 'New route'));
    await tester.pump();
    expect(sessions.restarts, [false, false]);
    await leave(tester);
  });

  testWidgets('an unreachable own proxy is named and leads to Tor settings', (
    tester,
  ) async {
    await pumpPage(tester);
    sessions.pending.complete(const Err(ExternalTorProxyUnavailableFailure()));
    await tester.pump();
    await tester.pump();

    expect(
      find.text('Bull could not connect to the configured SOCKS5 proxy.'),
      findsOneWidget,
    );
    expect(barDisabled(tester, 'New route'), isFalse);
    expect(barDisabled(tester, 'Snowflake'), isTrue);
    await tester.tap(find.byTooltip('Tor Settings'));
    expect(torSettingsOpened, 1);
    await leave(tester);
  });

  testWidgets('the server phase counts down to the probe deadline', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      TorReady(
        TorRoute(
          source: TorSource.embedded,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9150),
          evidence: TorReadinessEvidence.embeddedBootstrap,
          transport: TorTransport.direct,
        ),
      ),
    );
    final server = _HangingServer();
    sessions.pending.complete(Ok(server));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    String clock(Duration d) =>
        '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    final shown = {
      for (var s = 0; s <= 5; s++)
        clock(server.operationTimeout - Duration(seconds: s)),
    };
    final countdown = find.byWidgetPredicate(
      (widget) => widget is Text && shown.contains(widget.data),
    );
    expect(countdown, findsOneWidget);
    server.answer.complete(const Ok(null));
    await tester.pump();
    await leave(tester);
  });

  testWidgets('a recovery can skip the server with its vault key', (
    tester,
  ) async {
    await pumpPage(tester, flow: RecoverBullFlow.recoverVault);
    // The probe is still running: it must neither block nor hide the way out.
    expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
    expect(presentation.cubit.state.busy, isFalse);

    await tester.tap(find.widgetWithText(BullToolButton, 'Vault key'));
    await tester.pumpAndSettle();
    expect(find.text('Select Vault Provider'), findsOneWidget);
    await leave(tester);
  });

  bool barSelected(WidgetTester tester, String label) => tester
      .getSemantics(find.widgetWithText(BullToolButton, label))
      // ignore: deprecated_member_use
      .hasFlag(SemanticsFlag.isSelected);

  bool barPrimary(WidgetTester tester, String label) => tester
      .widget<BullToolButton>(find.widgetWithText(BullToolButton, label))
      .primary;

  group('bottom bar', () {
    testWidgets('searching direct: New route disabled, Snowflake neutral', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPage(tester, flow: .recoverVault);
      tor.add(const TorConnecting(source: .embedded, transport: .direct));
      await tester.pump();

      expect(barDisabled(tester, 'New route'), isTrue);
      expect(barDisabled(tester, 'Vault key'), isFalse);
      expect(barPrimary(tester, 'Snowflake'), isFalse);
      expect(barSelected(tester, 'Snowflake'), isFalse);
      expect(
        tester.getSemantics(find.widgetWithText(BullToolButton, 'New route')),
        matchesSemantics(
          label: 'New route',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
          // The shared bar exposes the selection state of every button.
          hasSelectedState: true,
        ),
      );
      expect(find.widgetWithText(BullToolButton, 'Snowflake'), findsOneWidget);
      semantics.dispose();
      await leave(tester);
    });

    testWidgets('searching on Snowflake: Snowflake is selected and red', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPage(tester);
      tor.add(const TorConnecting(source: .embedded, transport: .snowflake));
      await tester.pump();

      expect(barPrimary(tester, 'Snowflake'), isTrue);
      expect(barSelected(tester, 'Snowflake'), isTrue);
      expect(barPrimary(tester, 'New route'), isFalse);
      expect(barDisabled(tester, 'New route'), isTrue);
      semantics.dispose();
      await leave(tester);
    });

    testWidgets('connected: nothing left to retry', (tester) async {
      await pumpPage(tester, alreadyOnline: true, reduced: true);
      expect(barDisabled(tester, 'New route'), isTrue);
      await tester.pumpAndSettle();
      await leave(tester);
    });

    testWidgets('failed: New route retries and Snowflake forces Snowflake', (
      tester,
    ) async {
      await pumpTorFailure(
        tester,
        const TorBootstrapFailure('stalled', TorDiagnostic.cantBootstrap),
      );
      expect(barDisabled(tester, 'New route'), isFalse);
      expect(barDisabled(tester, 'Snowflake'), isFalse);
      expect(barSelected(tester, 'Snowflake'), isFalse);

      sessions.pending = Completer();
      await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
      await tester.pump();
      expect(sessions.snowflake, [false, true]);
      await leave(tester);
    });

    testWidgets('failed: New route restarts Tor', (tester) async {
      await pumpTorFailure(
        tester,
        const TorBootstrapFailure('stalled', TorDiagnostic.cantBootstrap),
      );
      sessions.pending = Completer();
      await tester.tap(find.widgetWithText(BullToolButton, 'New route'));
      await tester.pump();
      expect(sessions.restarts, [false, true]);
      expect(sessions.snowflake, [false, false]);
      await leave(tester);
    });

    testWidgets('failed on Snowflake: Snowflake stays selected', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpPage(tester);
      tor
        ..add(const TorConnecting(source: .embedded, transport: .snowflake))
        ..add(
          const TorUnavailable(
            source: .embedded,
            failure: TorBootstrapFailure(
              'stalled',
              TorDiagnostic.cantBootstrap,
            ),
          ),
        );
      sessions.pending.complete(const Err(KeyServerFailure(.unavailable)));
      await tester.pump();
      await tester.pump();

      expect(scene(tester).pose, BullConnectionPose.failed);
      expect(barSelected(tester, 'Snowflake'), isTrue);
      expect(barPrimary(tester, 'Snowflake'), isTrue);
      expect(barDisabled(tester, 'New route'), isFalse);
      expect(barDisabled(tester, 'Snowflake'), isFalse);
      semantics.dispose();
      await leave(tester);
    });

    testWidgets('Snowflake interrupts an attempt in flight', (tester) async {
      await pumpPage(tester);
      tor.add(const TorConnecting(source: .embedded, transport: .direct));
      await tester.pump();
      final stale = sessions.pending;
      sessions.pending = Completer();
      expect(barDisabled(tester, 'Snowflake'), isFalse);
      expect(scene(tester).route, BullConnectionRoute.direct);
      final deadAttempt = scene(tester).key;

      await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
      await tester.pump();
      expect(sessions.snowflake, [false, true]);
      expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
      // A new attempt: the scene restarts and forgets the dead attempt.
      expect(scene(tester).key, isNot(deadAttempt));
      expect(scene(tester).route, BullConnectionRoute.neutral);

      // The superseded attempt ends late: neither its failure nor its server
      // may land, and the server it opened is released.
      final late = _ClosingServer();
      stale.complete(Ok(late));
      await tester.pump();
      await tester.pump();
      expect(late.closes, 1);
      expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
      expect(presentation.cubit.state.failure, isNull);
      expect(presentation.cubit.state.keyServerFailures, 0);

      sessions.pending.complete(
        const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
      );
      await tester.pump();
      await tester.pump();
      expect(presentation.cubit.state.keyServer, KeyServerStatus.offline);
      expect(presentation.cubit.state.keyServerFailures, 1);
      await leave(tester);
    });

    testWidgets('tapping Snowflake again keeps the Snowflake attempt', (
      tester,
    ) async {
      await pumpPage(tester);
      tor.add(const TorConnecting(source: .embedded, transport: .direct));
      await tester.pump();
      final first = sessions.pending;
      sessions.pending = Completer();

      await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
      await tester.pump();
      expect(sessions.snowflake, [false, true]);

      await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
      await tester.pump();
      await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
      await tester.pump();
      expect(sessions.snowflake, [
        false,
        true,
      ], reason: 'a second tap must not restart the Snowflake attempt');
      expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
      first.complete(const Err(KeyServerFailure(.unavailable)));
      await leave(tester);
    });

    testWidgets('Snowflake supersedes a key-server probe in flight', (
      tester,
    ) async {
      await pumpPage(tester);
      final original = _HangingServer();
      sessions.pending.complete(Ok(original));
      await tester.pump();
      await tester.pump();
      expect(scene(tester).pose, BullConnectionPose.probing);
      expect(barDisabled(tester, 'Snowflake'), isFalse);

      sessions.pending = Completer();
      await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
      await tester.pump();
      expect(sessions.snowflake, [false, true]);

      // The probe of the superseded attempt answers late: it must not land.
      original.answer.complete(const Ok(null));
      await tester.pump();
      await tester.pump();
      expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
      await leave(tester);
    });

    testWidgets('Snowflake is not offered once connected', (tester) async {
      await pumpPage(tester, alreadyOnline: true, reduced: true);
      expect(presentation.cubit.state.keyServer, KeyServerStatus.online);
      expect(barDisabled(tester, 'Snowflake'), isTrue);
      await tester.pumpAndSettle();
      await leave(tester);
    });

    testWidgets('a stale failure does not end the Snowflake attempt', (
      tester,
    ) async {
      await pumpPage(tester);
      final stale = sessions.pending;
      sessions.pending = Completer();
      await tester.tap(find.widgetWithText(BullToolButton, 'Snowflake'));
      await tester.pump();
      stale.complete(
        const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
      );
      await tester.pump();
      await tester.pump();
      expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
      expect(presentation.cubit.state.failure, isNull);
      await leave(tester);
    });

    testWidgets('the whole page is OLED black and dark under a light theme', (
      tester,
    ) async {
      expect(testBullTheme.background, isNot(const Color(0xFF000000)));
      await pumpPage(tester);
      final scaffold = find.byType(Scaffold).first;
      final context = tester.element(scaffold);
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(context.bull.background, const Color(0xFF000000));
      expect(
        tester.widget<Scaffold>(scaffold).backgroundColor,
        const Color(0xFF000000),
      );
      expect(context.bull.text.computeLuminance(), greaterThan(0.5));
      final bar = tester.element(find.byType(BullToolButton).first);
      expect(Theme.of(bar).brightness, Brightness.dark);
      expect(bar.bull.background, const Color(0xFF000000));
      await leave(tester);
    });

    testWidgets('the Tor settings icon is in the top bar and navigates', (
      tester,
    ) async {
      await pumpPage(tester);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('Tor Settings'),
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(BullToolButton, 'Tor Settings'), findsNothing);
      await tester.tap(find.byTooltip('Tor Settings'));
      expect(torSettingsOpened, 1);
      await leave(tester);
    });
  });

  testWidgets('a new backup cannot skip the server', (tester) async {
    await pumpPage(tester);
    expect(find.widgetWithText(BullToolButton, 'Vault key'), findsNothing);
    await leave(tester);
  });

  testWidgets('the Tor phase counts down to the attempt deadline', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      TorConnecting(
        source: TorSource.embedded,
        transport: TorTransport.snowflake,
        circumvention: true,
        deadline: DateTime.now().add(const Duration(minutes: 10)),
      ),
    );
    await tester.pump();

    final countdown = find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          RegExp(r'^(9:5\d|10:00)$').hasMatch(widget.data ?? ''),
    );
    expect(countdown, findsOneWidget);
    expect(
      find.text(
        'Snowflake can take several minutes on a filtered network. Keep the app open.',
      ),
      findsOneWidget,
    );
    await leave(tester);
  });

  testWidgets('normal motion shows the finale and hands off once', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(const TorConnecting(source: .embedded, transport: .direct));
    await tester.pump();
    expect(scene(tester).route, BullConnectionRoute.direct);
    await completeProbe(tester);
    expect(scene(tester).pose, BullConnectionPose.connected);
    expect(scene(tester).route, BullConnectionRoute.neutral);
    await tester.pump(const Duration(milliseconds: 2450));
    expect(find.byType(PasswordInputPage), findsNothing);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(
        of: find.byType(BullRecoverBullConnection),
        matching: find.byType(RepaintBoundary),
      ),
    );
    final keyPixel = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        final scale = boundary.size.width / 336;
        final x = (227 * scale).floor();
        final y = (165 * scale).floor();
        return data?.getUint8((y * image.width + x) * 4) ?? 0;
      } finally {
        image.dispose();
      }
    });
    expect(
      keyPixel,
      greaterThan(200),
      reason: 'the key has reached the centre',
    );
    await tester.pump(const Duration(milliseconds: 49));
    expect(find.byType(PasswordInputPage), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputPage), findsOneWidget);
    tor.add(const TorStopped(.embedded));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputPage), findsOneWidget);
    expect(sessions.restarts, [false]);
    await leave(tester);
  });

  testWidgets('handoff is bounded and unique even with a muted ticker', (
    tester,
  ) async {
    await pumpPage(tester, muteTicker: true);
    await completeProbe(tester);
    await tester.pump();
    expect(scene(tester).pose, BullConnectionPose.connected);
    await tester.pump(const Duration(milliseconds: 2499));
    expect(find.byType(PasswordInputPage), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.byType(PasswordInputPage), findsOneWidget);
    tor.add(const TorStopped(.embedded));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(PasswordInputPage), findsOneWidget);
    expect(sessions.restarts, [false]);
    await leave(tester);
  });

  testWidgets('the configured proxy observation advances only its own stages', (
    tester,
  ) async {
    await pumpPage(tester, throughFlowNavigator: true);
    await tester.pump();
    tor.add(const TorConnecting(source: .external));
    await tester.pump();
    expect(scene(tester).route, BullConnectionRoute.neutral);
    expect(scene(tester).steps.first.state, BullConnectionStepState.active);
    expect(scene(tester).steps.last.state, BullConnectionStepState.waiting);
    tor.add(
      TorReady(
        TorRoute(
          source: .external,
          endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9151),
          evidence: .externalSocksHandshake,
        ),
      ),
    );
    await tester.pump();
    expect(scene(tester).steps.first.state, BullConnectionStepState.done);
    expect(scene(tester).steps.last.state, BullConnectionStepState.waiting);
    await completeProbe(tester);
    expect(scene(tester).pose, BullConnectionPose.connected);
    await leave(tester);
  });

  testWidgets(
    'a Tor observer error does not flash an error before a successful probe',
    (tester) async {
      await pumpPage(tester);
      tor.add(
        const TorUnavailable(
          source: .embedded,
          failure: TorUnexpectedFailure(),
        ),
      );
      await tester.pump();
      expect(scene(tester).pose, BullConnectionPose.searching);
      expect(scene(tester).steps.map((step) => step.state), [
        BullConnectionStepState.active,
        BullConnectionStepState.waiting,
      ]);
      tor.add(
        TorReady(
          TorRoute(
            source: .embedded,
            endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
            evidence: .embeddedBootstrap,
            transport: .direct,
          ),
        ),
      );
      await tester.pump();
      await completeProbe(tester);
      expect(scene(tester).pose, BullConnectionPose.connected);
      await leave(tester);
    },
  );

  for (final storageFailure in const [
    RecoverBullStorageFullFailure(),
    RecoverBullStorageDamagedFailure(),
    RecoverBullJournalFailure(),
  ]) {
    testWidgets('${storageFailure.runtimeType} at startup stays on consent', (
      tester,
    ) async {
      await pumpPage(
        tester,
        throughFlowNavigator: true,
        settingsFailure: storageFailure,
        flow: .recoverVault,
        size: const Size(1100, 850),
        pixelRatio: 1,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ServerConfirmationPage), findsOneWidget);
      expect(find.byType(BullRecoverBullConnection), findsNothing);
      expect(presentation.cubit.state.failure, same(storageFailure));
      expect(sessions.restarts, isEmpty);
      await leave(tester);
    });
  }

  testWidgets(
    'reduced motion hands off after a frame, without bootstrap replay',
    (tester) async {
      await pumpPage(tester, reduced: true, flow: .testVault);
      await completeProbe(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VaultProviderSelectionPage), findsOneWidget);
      expect(sessions.restarts, [false]);
      await leave(tester);
    },
  );

  testWidgets('an already online presentation never probes again', (
    tester,
  ) async {
    await pumpPage(tester, alreadyOnline: true);
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputPage), findsOneWidget);
    expect(sessions.restarts, [false]);
    await leave(tester);
  });

  testWidgets('the vault-key exit cancels the successful finale handoff', (
    tester,
  ) async {
    await pumpPage(tester, flow: .recoverVault);
    await completeProbe(tester);
    final bypass = find.widgetWithText(BullToolButton, 'Vault key');
    await tester.tap(bypass);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    final destination = tester.widget<VaultProviderSelectionPage>(
      find.byType(VaultProviderSelectionPage),
    );
    expect(destination.vaultKeyOnly, isTrue);
    await leave(tester);
  });

  testWidgets('the finale never navigates while the app is paused', (
    tester,
  ) async {
    await pumpPage(tester);
    await completeProbe(tester);
    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    lifecycle(.inactive);
    lifecycle(.hidden);
    lifecycle(.paused);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(PasswordInputPage), findsNothing);
    lifecycle(.hidden);
    lifecycle(.inactive);
    lifecycle(.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputPage), findsOneWidget);
    await leave(tester);
  });

  testWidgets('disposing the page cancels a pending handoff', (tester) async {
    await pumpPage(tester);
    await completeProbe(tester);
    await leave(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(PasswordInputPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back cancels the finale without replacing the previous page', (
    tester,
  ) async {
    await pumpPage(tester, viaNestedPush: true);
    await completeProbe(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Start connection'), findsOneWidget);
    expect(find.byType(PasswordInputPage), findsNothing);
    await leave(tester);
  });

  testWidgets('a covering settings route suspends handoff until return', (
    tester,
  ) async {
    await pumpPage(tester);
    final root = Navigator.of(tester.element(find.byType(RecoverBullFlowHost)));
    await completeProbe(tester);
    unawaited(
      root.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Settings route')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Settings route'), findsOneWidget);
    expect(find.byType(PasswordInputPage, skipOffstage: false), findsNothing);
    root.pop();
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputPage), findsOneWidget);
    await leave(tester);
  });

  testWidgets('settled diagnostics stay non-terminal and clear on recovery', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      const TorConnecting(
        source: .embedded,
        transport: .direct,
        diagnostic: .clockSkewed,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(scene(tester).pose, BullConnectionPose.held);
    final button = find.widgetWithText(BullToolButton, 'New route');
    expect(tester.widget<BullToolButton>(button).disabled, isTrue);
    tor.add(const TorConnecting(source: .embedded, transport: .direct));
    await tester.pump();
    expect(scene(tester).pose, BullConnectionPose.searching);
    expect(tester.widget<BullToolButton>(button).disabled, isTrue);
    await leave(tester);
  });

  testWidgets('small screen scrolls to named actions after a long failure', (
    tester,
  ) async {
    await pumpPage(
      tester,
      flow: .recoverVault,
      reduced: true,
      size: const Size(320, 568),
      pixelRatio: 1,
      textScaler: TextScaler.linear(1.6),
    );
    final semantics = tester.ensureSemantics();
    tor.add(
      const TorUnavailable(source: .embedded, failure: TorStorageFailure()),
    );
    sessions.pending.complete(const Err(KeyServerFailure(.unavailable)));
    await tester.pump();
    final scroll = tester.widget<Scrollbar>(find.byType(Scrollbar));
    expect(scroll.thumbVisibility, isTrue);
    expect(scroll.controller?.position.maxScrollExtent, greaterThan(0));
    final action = find.widgetWithText(BullToolButton, 'Vault key');
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(action).width, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await leave(tester);
  });

  testWidgets('the connection and its stages respect a right-to-left locale', (
    tester,
  ) async {
    await pumpPage(
      tester,
      locale: const Locale('ar'),
      reduced: true,
      size: const Size(390, 844),
      pixelRatio: 1,
      textScaler: TextScaler.linear(1.2),
    );
    tor.add(const TorConnecting(source: .embedded, transport: .snowflake));
    await tester.pump();
    final context = tester.element(find.byType(BullRecoverBullConnection));
    expect(Directionality.of(context), TextDirection.rtl);
    expect(Localizations.localeOf(context).languageCode, 'ar');
    expect(scene(tester).route, BullConnectionRoute.snowflake);
    expect(scene(tester).steps.first.state, BullConnectionStepState.active);
    expect(tester.takeException(), isNull);
    await leave(tester);
  });

  testWidgets('a lost consent cannot open the route or blame a stage', (
    tester,
  ) async {
    await pumpPage(tester, consent: false);
    await tester.pump();
    expect(sessions.restarts, isEmpty);
    expect(scene(tester).pose, BullConnectionPose.failed);
    expect(scene(tester).steps, isEmpty);
    await leave(tester);
  });

  testWidgets('expired display deadline does not terminate a live attempt', (
    tester,
  ) async {
    await pumpPage(tester);
    tor.add(
      TorConnecting(
        source: .embedded,
        transport: .direct,
        deadline: DateTime.now().subtract(const Duration(seconds: 1)),
      ),
    );
    await tester.pump();
    expect(find.text('0:00'), findsOneWidget);
    expect(scene(tester).pose, BullConnectionPose.searching);
    expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
    await leave(tester);
  });

  testWidgets('a real HTTP failure stays on the server step with its status', (
    tester,
  ) async {
    await pumpPage(tester);
    final server = _HangingServer();
    sessions.pending.complete(Ok(server));
    await tester.pump();
    server.answer.complete(
      const Err(
        KeyServerFailure(.unavailable, httpStatus: 429, cause: .httpError),
      ),
    );
    await tester.pump();
    expect(scene(tester).steps.map((step) => step.state), [
      BullConnectionStepState.done,
      BullConnectionStepState.failed,
    ]);
    expect(find.text('HTTP 429'), findsOneWidget);
    expect(find.text('HTTP 503'), findsNothing);
    await leave(tester);
  });

  testWidgets('a new route rechecks the same ready external proxy', (
    tester,
  ) async {
    await pumpPage(tester);
    final proxy = TorRoute(
      source: .external,
      endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9151),
      evidence: .externalSocksHandshake,
    );
    tor.add(TorReady(proxy));
    final failedServer = _HangingServer();
    sessions.pending.complete(Ok(failedServer));
    await tester.pump();
    failedServer.answer.complete(
      const Err(
        KeyServerFailure(.unavailable, cause: .httpError, httpStatus: 503),
      ),
    );
    await tester.pump();
    expect(scene(tester).steps.first.state, BullConnectionStepState.done);
    expect(scene(tester).steps.last.state, BullConnectionStepState.failed);
    sessions.pending = Completer();
    final retry = find.widgetWithText(BullToolButton, 'New route');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(sessions.restarts, [false, false]);

    // The Settings adapter publishes this while it rechecks the same SOCKS
    // endpoint. Its former readiness is no longer the current observation.
    tor.add(const TorConnecting(source: .external));
    await tester.pump();
    expect(presentation.cubit.state.tor, isA<TorConnecting>());
    expect(scene(tester).route, BullConnectionRoute.neutral);
    expect(scene(tester).steps.first.state, BullConnectionStepState.active);
    expect(scene(tester).steps.last.state, BullConnectionStepState.waiting);
    tor.add(TorReady(proxy));
    await tester.pump();
    expect(scene(tester).steps.first.state, BullConnectionStepState.done);
    expect(scene(tester).steps.last.state, BullConnectionStepState.waiting);
    await completeProbe(tester);
    expect(scene(tester).pose, BullConnectionPose.connected);
    await leave(tester);
  });

  testWidgets('retry drops the old Tor deadline and accepts a fresh one', (
    tester,
  ) async {
    await pumpPage(tester);
    final now = DateTime.now();
    final oldDeadline = now.add(const Duration(minutes: 4));
    final nextDeadline = now.add(const Duration(minutes: 7));
    final oldClock = find.textContaining(RegExp(r'^(3:5\d|4:00)$'));
    final nextClock = find.textContaining(RegExp(r'^(6:5\d|7:00)$'));
    tor.add(
      TorConnecting(
        source: .embedded,
        transport: .direct,
        deadline: oldDeadline,
      ),
    );
    await tester.pump();
    expect(oldClock, findsOneWidget);
    sessions.pending.complete(const Err(KeyServerFailure(.unavailable)));
    await tester.pump();
    await tester.pump();
    final retry = find.widgetWithText(BullToolButton, 'New route');
    await tester.ensureVisible(retry);
    sessions.pending = Completer();
    await tester.tap(retry);
    await tester.pump();
    expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
    expect(oldClock, findsNothing);
    expect(nextClock, findsNothing);

    tor.add(
      TorConnecting(
        source: .embedded,
        transport: .snowflake,
        deadline: nextDeadline,
      ),
    );
    await tester.pump();
    expect(oldClock, findsNothing);
    expect(nextClock, findsOneWidget);
    await leave(tester);
  });

  for (final (locale, label, headline) in [
    (const Locale('en'), 'Server', 'RecoverBull Server'),
    (const Locale('fr'), 'Serveur', 'Serveur RecoverBull'),
  ]) {
    testWidgets(
      '$locale keeps the server step short without changing the probe headline',
      (tester) async {
        await pumpPage(
          tester,
          locale: locale,
          size: const Size(320, 568),
          pixelRatio: 1,
          textScaler: TextScaler.linear(1.2),
          reduced: true,
        );
        final semantics = tester.ensureSemantics();
        await tester.pump();
        expect(scene(tester).steps, hasLength(2));
        expect(scene(tester).steps.last.label, label);
        expect(find.text(headline), findsNothing);
        expect(find.bySemanticsLabel(label), findsOneWidget);
        final text = find.text(label);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
        final end = paragraph.getBoxesForSelection(
          TextSelection(
            baseOffset: label.length - 1,
            extentOffset: label.length,
          ),
        );
        expect(end.single.right, lessThanOrEqualTo(paragraph.size.width));
        expect(tester.takeException(), isNull);

        final server = _HangingServer();
        sessions.pending.complete(Ok(server));
        await tester.pump();
        await tester.pump();
        expect(scene(tester).status, headline);
        expect(scene(tester).steps.last.label, label);
        expect(
          find.text(headline),
          findsOneWidget,
          reason: 'headline only, not a step label',
        );
        server.answer.complete(const Ok(null));
        await tester.pump();
        semantics.dispose();
        await leave(tester);
      },
    );
  }

  test('a ready route survives a directory refresh without blockage', () async {
    build();
    final cubit = presentation.cubit;
    final route = TorRoute(
      source: TorSource.embedded,
      endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9150),
      evidence: TorReadinessEvidence.embeddedBootstrap,
      transport: TorTransport.direct,
    );
    tor.add(TorReady(route));
    tor.add(
      const TorConnecting(
        source: TorSource.embedded,
        transport: TorTransport.direct,
      ),
    );
    expect(cubit.state.tor, isA<TorReady>());

    tor.add(
      const TorConnecting(
        source: TorSource.embedded,
        transport: TorTransport.direct,
        diagnostic: TorDiagnostic.cantReachTor,
      ),
    );
    expect(cubit.state.tor, isA<TorConnecting>());
    await presentation.close();
    await tor.close();
  });
}

final class _Sessions implements KeyServerSessionRepository {
  Completer<Result<KeyServerRepository, RecoverBullFailure>> pending =
      Completer();
  final List<bool> restarts = [];
  final List<bool> snowflake = [];

  @override
  Future<Result<KeyServerRepository, RecoverBullFailure>> open(
    Uri server, {
    BitcoinNetwork? network,
    bool restartEmbedded = false,
    bool viaSnowflake = false,
  }) {
    restarts.add(restartEmbedded);
    snowflake.add(viaSnowflake);
    return pending.future;
  }
}

final class _ClosingServer extends Fake implements KeyServerRepository {
  int closes = 0;

  @override
  Future<void> close() async => closes++;
}

final class _HangingServer extends Fake implements KeyServerRepository {
  final answer = Completer<Result<void, RecoverBullFailure>>();

  @override
  Duration get operationTimeout =>
      keyServerOperationTimeout(TorTransport.direct);

  @override
  Future<Result<void, RecoverBullFailure>> probe() => answer.future;

  @override
  Future<void> close() async {}
}

final class _Metadata extends Fake implements BackupMetadataRepository {
  final bool consent;

  _Metadata({required this.consent});

  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async => Ok(
    BackupSettings(
      server: Uri.parse(
        'http://5m7enm5y77tdgmaf3d5xuwa5c7fjma7v5ljtwxu4q5jtq6b5utspmpyd.onion',
      ),
      permissionGranted: consent,
      monitoringEnabled: false,
      generation: 1,
    ),
  );
}

final class _Monitoring extends Fake implements AttemptMonitoringRepository {}

final class _Files extends Fake implements FileSystem {}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Vaults extends Fake implements VaultRepository {}

final class _Wallets extends Fake implements RecoverBullWalletPort {}
