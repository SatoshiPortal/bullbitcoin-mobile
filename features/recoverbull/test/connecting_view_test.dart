import 'dart:async';
import 'dart:ui' show ImageByteFormat;

import 'package:bull_recoverbull/bull_recoverbull.dart';
import 'package:recoverbull_pages/recoverbull_pages.dart';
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
import 'package:bull_recoverbull/src/views/connecting_view.dart';
import 'package:bull_recoverbull/src/views/password_input_view.dart';
import 'package:bull_recoverbull/src/views/server_confirmation_view.dart';
import 'package:bull_recoverbull/src/views/settings_view.dart';
import 'package:bull_recoverbull/src/views/vault_setup_intro_view.dart';
import 'package:bull_recoverbull/src/views/vault_provider_selection_view.dart';
import 'package:bull_recoverbull/src/widgets/key_server_url_sheet.dart';
import 'package:bull_recoverbull/src/recoverbull_flow_navigator.dart';
import 'package:bull_tor/tor.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullConnectionPose,
        BullConnectionRoute,
        BullConnectionStepState,
        BullValueLink,
        BullValueSheet,
        BullRecoverBullConnection,
        BullTextFormField;
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _filtered = 'Connection appears filtered';

void main() {
  late StreamController<TorConnectionState> tor;
  late _Sessions sessions;
  late _Metadata metadata;
  late VaultFlowPresentation presentation;
  late int torSettingsOpened;
  var snowflakeAvailable = true;

  // Built inside each test: a cubit created in setUp would deliver its
  // states outside the widget test's fake async zone.
  void build({bool consent = true, RecoverBullFailure? settingsFailure}) {
    tor = StreamController<TorConnectionState>.broadcast(sync: true);
    sessions = _Sessions();
    torSettingsOpened = 0;
    metadata = _Metadata(consent: consent);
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
    Widget? page,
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
                  page:
                      page ??
                      (viaNestedPush
                          ? Builder(
                              builder: (context) => Scaffold(
                                body: TextButton(
                                  onPressed: () => unawaited(
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => const ConnectingView(),
                                      ),
                                    ),
                                  ),
                                  child: const Text('Start connection'),
                                ),
                              ),
                            )
                          : const ConnectingView()),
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
    expect(find.widgetWithText(BullButton, 'NEW ROUTE'), findsNothing);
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

    expect(find.widgetWithText(BullButton, 'NEW ROUTE'), findsNothing);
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
      await tester.ensureVisible(
        find.widgetWithText(BullButton, 'TOR SETTINGS'),
      );
      await tester.tap(find.widgetWithText(BullButton, 'TOR SETTINGS'));
      expect(torSettingsOpened, 1);

      sessions.pending = Completer();
      await tester.tap(find.widgetWithText(BullButton, 'NEW ROUTE'));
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

    expect(find.widgetWithText(BullButton, 'NEW ROUTE'), findsOneWidget);
    sessions.pending = Completer();
    await tester.ensureVisible(
      find.widgetWithText(BullButton, 'USE SNOWFLAKE'),
    );
    await tester.tap(find.widgetWithText(BullButton, 'USE SNOWFLAKE'));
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
    expect(find.widgetWithText(BullButton, 'NEW ROUTE'), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'USE SNOWFLAKE'), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'TOR SETTINGS'), findsOneWidget);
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

    await tester.ensureVisible(find.widgetWithText(BullButton, 'TOR SETTINGS'));
    await tester.tap(find.widgetWithText(BullButton, 'TOR SETTINGS'));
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
    expect(find.widgetWithText(BullButton, 'NEW ROUTE'), findsOneWidget);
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

    expect(find.widgetWithText(BullButton, 'NEW ROUTE'), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'USE SNOWFLAKE'), findsNothing);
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
    await tester.ensureVisible(find.widgetWithText(BullButton, 'NEW ROUTE'));
    await tester.tap(find.widgetWithText(BullButton, 'NEW ROUTE'));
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
    expect(find.widgetWithText(BullButton, 'NEW ROUTE'), findsOneWidget);
    expect(find.widgetWithText(BullButton, 'USE SNOWFLAKE'), findsNothing);
    await tester.ensureVisible(find.widgetWithText(BullButton, 'TOR SETTINGS'));
    await tester.tap(find.widgetWithText(BullButton, 'TOR SETTINGS'));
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
    // The probe is still running: it must not block the page, and the vault
    // key is offered only once the connection has failed.
    expect(presentation.cubit.state.keyServer, KeyServerStatus.connecting);
    expect(presentation.cubit.state.busy, isFalse);
    expect(find.text('ENTER A VAULT KEY INSTEAD'), findsNothing);

    sessions.pending.complete(
      const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
    );
    await tester.pump();
    await tester.pump();
    await tester.ensureVisible(find.text('ENTER A VAULT KEY INSTEAD'));
    await tester.tap(find.text('ENTER A VAULT KEY INSTEAD'));
    await tester.pumpAndSettle();
    expect(find.text('Select Vault Provider'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('the vault-key button appears only after the connection failed', (
    tester,
  ) async {
    await pumpPage(tester, flow: RecoverBullFlow.recoverVault);
    final bypass = find.widgetWithText(BullButton, 'ENTER A VAULT KEY INSTEAD');
    expect(find.byType(BullRecoverBullConnection), findsOneWidget);
    expect(bypass, findsNothing);

    // Still connecting after the Tor route is up and the server is probed.
    final server = _HangingServer();
    sessions.pending.complete(Ok(server));
    await tester.pump();
    await tester.pump();
    expect(scene(tester).pose, BullConnectionPose.probing);
    expect(bypass, findsNothing);

    server.answer.complete(
      const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
    );
    await tester.pump();
    await tester.pump();
    expect(scene(tester).pose, BullConnectionPose.failed);
    expect(bypass, findsOneWidget);
    await leave(tester);
  });

  testWidgets('a new backup cannot skip the server', (tester) async {
    await pumpPage(tester);
    expect(find.text('ENTER A VAULT KEY INSTEAD'), findsNothing);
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
    await tester.pump(const Duration(milliseconds: 1850));
    expect(find.byType(PasswordInputView), findsNothing);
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
    expect(find.byType(PasswordInputView), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputView), findsOneWidget);
    tor.add(const TorStopped(.embedded));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputView), findsOneWidget);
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
    await tester.pump(const Duration(milliseconds: 1899));
    expect(find.byType(PasswordInputView), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.byType(PasswordInputView), findsOneWidget);
    tor.add(const TorStopped(.embedded));
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(PasswordInputView), findsOneWidget);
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

  group('the vault setup page before the destination', () {
    Future<void> pumpIntro(
      WidgetTester tester, {
      bool consent = false,
      Size size = const Size(360, 780),
    }) async {
      await pumpPage(
        tester,
        consent: consent,
        page: const VaultSetupIntroView(),
        size: size,
        pixelRatio: 1,
      );
      await presentation.cubit.settings();
      await tester.pump();
    }

    testWidgets('lists the vault, its key server and the way in, in order', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpIntro(tester);
      await tester.pumpAndSettle();
      final order = [
        find.text('ENCRYPTED VAULT'),
        find.text('NOT SET UP'),
        find.textContaining('An encrypted copy of your wallet'),
        find.text('KEY SERVER'),
        find.text('Server'),
        find.text('URL'),
        find.bySemanticsLabel('Learn more about RecoverBull'),
        find.byType(BullButton),
      ];
      var previous = -1.0;
      for (final finder in order) {
        expect(finder, findsOneWidget);
        final top = tester.getTopLeft(finder).dy;
        expect(top, greaterThan(previous), reason: '$finder is out of order');
        previous = top;
      }
      expect(find.text('Default'), findsOneWidget);
      final serverLink = find.bySemanticsLabel(
        'URL, $recoverBullDefaultServerUrl',
      );
      expect(serverLink, findsOneWidget);
      expect(find.text('Using Default Server'), findsNothing);
      expect(
        find.text('We will connect to this server through Tor'),
        findsNothing,
      );
      expect(find.text('Status'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Key server')),
        isSemantics(isHeader: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Not set up')),
        isSemantics(isHeader: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Set up vault')),
        isSemantics(isButton: true, isEnabled: true),
      );
      expect(find.bySemanticsLabel('Change'), findsOneWidget);
      expect(
        tester.getSemantics(serverLink),
        isSemantics(isButton: true, isEnabled: true),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
      await leave(tester);
    });

    testWidgets('the truncated URL opens its full value with Copy only', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpIntro(tester);
      await tester.pumpAndSettle();
      expect(find.byType(BullValueSheet), findsNothing);
      await tester.tap(find.byType(BullValueLink));
      await tester.pumpAndSettle();
      expect(find.byType(BullValueSheet), findsOneWidget);
      expect(find.text('Server URL'), findsOneWidget);
      final sheet = tester.widget<BullValueSheet>(find.byType(BullValueSheet));
      expect(sheet.value, presentation.cubit.state.settings?.server.toString());
      expect(sheet.value.length, greaterThan('5m7enm5…d.onion'.length));
      expect(
        find.descendant(
          of: find.byType(BullValueSheet),
          matching: find.text(sheet.value),
        ),
        findsOneWidget,
      );
      expect(sheet.actions, isEmpty);
      expect(find.text(sheet.copyLabel), findsOneWidget);
      expect(
        find.textContaining(RegExp('share', caseSensitive: false)),
        findsNothing,
      );
      expect(find.text('Share'), findsNothing);
      handle.dispose();
      await leave(tester);
    });

    testWidgets('an unreachable key server has no variant of this page', (
      tester,
    ) async {
      await pumpIntro(tester, consent: true);
      await tester.pumpAndSettle();
      sessions.pending.complete(
        const Err(KeyServerFailure(KeyServerFailureKind.unavailable)),
      );
      unawaited(presentation.cubit.connect());
      await tester.pumpAndSettle();
      expect(presentation.cubit.state.keyServer, KeyServerStatus.offline);
      expect(find.text('Status'), findsNothing);
      expect(find.text('Unreachable'), findsNothing);
      expect(find.text('Key server unreachable'), findsNothing);
      expect(find.textContaining('Connection failed over Tor'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('RETRY'), findsNothing);
      expect(find.text('NOT SET UP'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Set up vault')),
        isSemantics(isButton: true),
      );
      await leave(tester);
    });

    for (final (name, page) in const [
      ('setup', VaultSetupIntroView()),
      ('confirmation', ServerConfirmationView()),
    ]) {
      for (final (server, network, custom) in [
        (
          'http://ait7jqiiv2gobns4t7cjg2mlalnsguxhahoeqiezux4ktajbev2uslyd.onion',
          BitcoinNetwork.regtest,
          false,
        ),
        (
          'http://ait7jqiiv2gobns4t7cjg2mlalnsguxhahoeqiezux4ktajbev2uslyd.onion',
          BitcoinNetwork.mainnet,
          true,
        ),
        ('http://regtest.recoverbull.onion:3000', BitcoinNetwork.regtest, true),
      ]) {
        testWidgets(
          'the $name page calls $server on $network custom: $custom',
          (tester) async {
            await pumpPage(
              tester,
              consent: false,
              page: page,
              size: const Size(1080, 2340),
              pixelRatio: 1,
            );
            metadata
              ..server = Uri.parse(server)
              ..network = network
              ..serverEditable = false;
            await presentation.cubit.settings();
            await tester.pumpAndSettle();

            expect(
              find.text(
                'You are using a custom RecoverBull server. Make sure you trust this server.',
              ),
              custom ? findsOneWidget : findsNothing,
            );
            await leave(tester);
          },
        );
      }
    }

    testWidgets(
      'Change opens the key server URL bottom sheet, saves, and resets to default',
      (tester) async {
        final handle = tester.ensureSemantics();
        await pumpIntro(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Change'));
        await tester.pumpAndSettle();

        expect(find.byType(BullBottomSheet), findsOneWidget);
        expect(find.byType(KeyServerUrlSheet), findsOneWidget);
        expect(find.byType(SettingsView), findsNothing);
        expect(find.text('Key Server URL'), findsOneWidget);
        final sheet = find.byType(KeyServerUrlSheet);
        final saveButton = find.descendant(
          of: sheet,
          matching: find.bySemanticsLabel('Save'),
        );
        final defaultButton = find.descendant(
          of: sheet,
          matching: find.bySemanticsLabel('Default'),
        );
        expect(saveButton, findsOneWidget);
        expect(defaultButton, findsNothing);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        const customUrl = 'http://customserver1234.onion';
        expect(
          find.descendant(of: sheet, matching: find.byType(BullTextFormField)),
          findsOneWidget,
        );
        await tester.enterText(
          find.descendant(of: sheet, matching: find.byType(EditableText)),
          customUrl,
        );
        await tester.pump();
        expect(defaultButton, findsOneWidget);

        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(find.byType(KeyServerUrlSheet), findsNothing);
        expect(presentation.cubit.state.settings?.server.toString(), customUrl);
        expect(find.text('Custom'), findsOneWidget);
        expect(find.bySemanticsLabel('URL, $customUrl'), findsOneWidget);
        expect(
          find.text(
            'You are using a custom RecoverBull server. Make sure you trust this server.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.bySemanticsLabel('Change'));
        await tester.pumpAndSettle();
        expect(find.byType(KeyServerUrlSheet), findsOneWidget);
        expect(defaultButton, findsOneWidget);

        await tester.tap(defaultButton);
        await tester.pumpAndSettle();

        expect(find.byType(KeyServerUrlSheet), findsNothing);
        expect(
          presentation.cubit.state.settings?.server.toString(),
          recoverBullDefaultServerUrl,
        );
        expect(find.text('Default'), findsOneWidget);
        expect(
          find.bySemanticsLabel('URL, $recoverBullDefaultServerUrl'),
          findsOneWidget,
        );
        handle.dispose();
        await leave(tester);
      },
    );

    testWidgets(
      'key server URL sheet validates invalid input and stays open on failure',
      (tester) async {
        final handle = tester.ensureSemantics();
        await pumpIntro(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Change'));
        await tester.pumpAndSettle();

        final sheet = find.byType(KeyServerUrlSheet);
        final field = find.descendant(
          of: sheet,
          matching: find.byType(EditableText),
        );
        final saveButton = find.descendant(
          of: sheet,
          matching: find.bySemanticsLabel('Save'),
        );

        await tester.enterText(field, '   ');
        await tester.tap(saveButton);
        await tester.pump();
        expect(find.text('URL is required'), findsOneWidget);
        expect(find.byType(KeyServerUrlSheet), findsOneWidget);

        await tester.enterText(field, 'https://custom.onion');
        await tester.tap(saveButton);
        await tester.pump();
        expect(find.text('URL must be HTTP'), findsOneWidget);
        expect(find.byType(KeyServerUrlSheet), findsOneWidget);

        await tester.enterText(field, 'http://example.com');
        await tester.tap(saveButton);
        await tester.pump();
        expect(find.text('URL must end with .onion'), findsOneWidget);
        expect(find.byType(KeyServerUrlSheet), findsOneWidget);

        await tester.enterText(field, 'http://custom.onion?bad=1');
        await tester.tap(saveButton);
        await tester.pump();
        expect(find.text('URL is not valid'), findsOneWidget);
        expect(find.byType(KeyServerUrlSheet), findsOneWidget);

        metadata.changeFailure = const RecoverBullStorageFullFailure();
        await tester.enterText(field, 'http://custom.onion');
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(find.byType(KeyServerUrlSheet), findsOneWidget);
        expect(
          find.descendant(
            of: sheet,
            matching: find.textContaining('Your phone storage is full'),
          ),
          findsOneWidget,
        );
        expect(
          presentation.cubit.state.settings?.server.toString(),
          recoverBullDefaultServerUrl,
        );

        await tester.tap(
          find.descendant(of: sheet, matching: find.byTooltip('Close')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(KeyServerUrlSheet), findsNothing);
        handle.dispose();
        await leave(tester);
      },
    );

    testWidgets('creating a vault shows one page before the connection', (
      tester,
    ) async {
      await pumpPage(
        tester,
        consent: false,
        throughFlowNavigator: true,
        size: const Size(360, 780),
        pixelRatio: 1,
      );
      await tester.pumpAndSettle();
      expect(find.byType(VaultSetupIntroView), findsOneWidget);
      expect(find.byType(ServerConfirmationView), findsNothing);
      await tester.tap(find.byType(BullButton));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(find.byType(VaultSetupIntroView), findsNothing);
      expect(find.byType(ServerConfirmationView), findsNothing);
      expect(find.byType(BullRecoverBullConnection), findsOneWidget);
      await leave(tester);
    });
  });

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
      expect(find.byType(ServerConfirmationView), findsOneWidget);
      expect(find.byType(BullRecoverBullConnection), findsNothing);
      expect(presentation.cubit.state.failure, same(storageFailure));
      expect(sessions.restarts, isEmpty);
      await leave(tester);
    });
  }

  testWidgets('recoverVault opens provider selection directly when consented', (
    tester,
  ) async {
    await pumpPage(
      tester,
      throughFlowNavigator: true,
      consent: true,
      flow: .recoverVault,
    );
    await tester.pumpAndSettle();
    expect(find.byType(VaultProviderSelectionView), findsOneWidget);
    expect(find.byType(ConnectingView), findsNothing);
    expect(sessions.restarts, isEmpty);
    await leave(tester);
  });

  testWidgets(
    'recoverVault opens provider selection directly after accepting consent',
    (tester) async {
      await pumpPage(
        tester,
        throughFlowNavigator: true,
        consent: false,
        flow: .recoverVault,
        size: const Size(1100, 850),
        pixelRatio: 1,
      );
      await tester.pumpAndSettle();
      expect(find.byType(ServerConfirmationView), findsOneWidget);
      await tester.tap(
        find.byWidgetPredicate((w) => w is BullButton && w.label == 'Continue'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(VaultProviderSelectionView), findsOneWidget);
      expect(find.byType(ConnectingView), findsNothing);
      expect(sessions.restarts, isEmpty);
      await leave(tester);
    },
  );

  testWidgets(
    'reduced motion hands off after a frame, without bootstrap replay',
    (tester) async {
      await pumpPage(tester, reduced: true, flow: .testVault);
      await completeProbe(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(VaultProviderSelectionView), findsOneWidget);
      expect(sessions.restarts, [false]);
      await leave(tester);
    },
  );

  testWidgets('an already online presentation never probes again', (
    tester,
  ) async {
    await pumpPage(tester, alreadyOnline: true);
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputView), findsOneWidget);
    expect(sessions.restarts, [false]);
    await leave(tester);
  });

  testWidgets(
    'the vault-key exit after a failed connection stays on its page',
    (tester) async {
      await pumpPage(tester, flow: .recoverVault);
      sessions.pending.complete(const Err(KeyServerFailure(.unavailable)));
      await tester.pump();
      await tester.pump();
      final bypass = find.text('ENTER A VAULT KEY INSTEAD');
      await tester.ensureVisible(bypass);
      await tester.tap(bypass);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(PasswordInputView), findsNothing);
      final destination = tester.widget<VaultProviderSelectionView>(
        find.byType(VaultProviderSelectionView),
      );
      expect(destination.vaultKeyOnly, isTrue);
      await leave(tester);
    },
  );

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
    expect(find.byType(PasswordInputView), findsNothing);
    lifecycle(.hidden);
    lifecycle(.inactive);
    lifecycle(.resumed);
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputView), findsOneWidget);
    await leave(tester);
  });

  testWidgets('disposing the page cancels a pending handoff', (tester) async {
    await pumpPage(tester);
    await completeProbe(tester);
    await leave(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(PasswordInputView), findsNothing);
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
    expect(find.byType(PasswordInputView), findsNothing);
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
    expect(find.byType(PasswordInputView, skipOffstage: false), findsNothing);
    root.pop();
    await tester.pumpAndSettle();
    expect(find.byType(PasswordInputView), findsOneWidget);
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
    final button = find.widgetWithText(BullButton, 'NEW ROUTE');
    expect(tester.widget<BullButton>(button).disabled, isTrue);
    tor.add(const TorConnecting(source: .embedded, transport: .direct));
    await tester.pump();
    expect(scene(tester).pose, BullConnectionPose.searching);
    expect(button, findsNothing);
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
    final action = find.widgetWithText(BullButton, 'ENTER A VAULT KEY INSTEAD');
    await tester.ensureVisible(action);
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
    final retry = find.widgetWithText(BullButton, 'NEW ROUTE');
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
    final retry = find.widgetWithText(BullButton, 'NEW ROUTE');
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
  bool consent;
  bool serverEditable = true;
  BitcoinNetwork? network;
  Uri server = Uri.parse(recoverBullDefaultServerUrl);
  int generation = 1;
  RecoverBullFailure? changeFailure;

  _Metadata({required this.consent});

  @override
  Future<Result<void, RecoverBullFailure>> acceptServer(
    Uri displayedServer,
  ) async {
    consent = true;
    return const Ok(null);
  }

  @override
  Future<Result<void, RecoverBullFailure>> changeServer(Uri newServer) async {
    final failure = changeFailure;
    if (failure != null) return Err(failure);
    server = newServer;
    consent = false;
    generation++;
    return const Ok(null);
  }

  @override
  Future<Result<BackupSettings, RecoverBullFailure>> settings() async => Ok(
    BackupSettings(
      server: server,
      permissionGranted: consent,
      monitoringEnabled: false,
      generation: generation,
      serverEditable: serverEditable,
      network: network,
    ),
  );
}

final class _Monitoring extends Fake implements AttemptMonitoringRepository {}

final class _Files extends Fake implements FileSystem {}

final class _Drive extends Fake implements GoogleDriveRepository {}

final class _Vaults extends Fake implements VaultRepository {}

final class _Wallets extends Fake implements RecoverBullWalletPort {}
