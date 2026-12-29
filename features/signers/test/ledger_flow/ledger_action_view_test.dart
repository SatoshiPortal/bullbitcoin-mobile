import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:signers/routes.dart';
import 'package:signers/src/ledger/domain/entities/ledger_device_entity.dart';
import 'package:signers/src/ledger/domain/ledger_failure.dart';
import 'package:signers/src/ledger/domain/usecases/connect_ledger_device_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/disconnect_ledger_device_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/dispose_ledger_connections_usecase.dart';
import 'package:signers/src/ledger/domain/usecases/scan_ledger_devices_usecase.dart';
import 'package:signers/src/ledger_flow/ledger_action.dart';
import 'package:signers/src/ledger_flow/ledger_action_view.dart';
import 'package:signers/src/signer_device.dart';

class _MockScan extends Mock implements ScanLedgerDevicesUsecase {}

class _MockConnect extends Mock implements ConnectLedgerDeviceUsecase {}

class _MockDisconnect extends Mock implements DisconnectLedgerDeviceUsecase {}

class _MockDispose extends Mock implements DisposeLedgerConnectionsUsecase {}

void main() {
  late GetIt services;
  late Completer<Result<List<LedgerDeviceEntity>, LedgerFailure>> scanResult;

  setUpAll(() {
    registerFallbackValue(
      const LedgerDeviceEntity(
        id: 'fallback',
        name: 'Nano X',
        connectionType: LedgerConnectionType.ble,
        deviceType: SignerDevice.ledgerNanoX,
      ),
    );
  });

  setUp(() {
    final scan = _MockScan();
    final connect = _MockConnect();
    when(() => connect.execute(any()))
        .thenAnswer((_) => Completer<Result<void, LedgerFailure>>().future);
    final dispose = _MockDispose();
    when(() => scan.execute(deviceType: any(named: 'deviceType')))
        .thenAnswer((_) => scanResult.future);
    when(dispose.execute)
        .thenAnswer((_) async => const Ok<void, LedgerFailure>(null));
    services = GetIt.asNewInstance()
      ..registerSingleton<ScanLedgerDevicesUsecase>(scan)
      ..registerSingleton<ConnectLedgerDeviceUsecase>(connect)
      ..registerSingleton<DisconnectLedgerDeviceUsecase>(_MockDisconnect())
      ..registerSingleton<DisposeLedgerConnectionsUsecase>(dispose);
  });
  tearDown(() => services.reset());

  Future<void> startScanning(WidgetTester tester, SignerDevice? device) async {
    scanResult = Completer();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          SignersLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: SignersLocalizations.supportedLocales,
        home: LedgerActionView(
          services: services,
          action: const LedgerAction.importWallet(),
          parameters: LedgerRouteParams(
            network: NetworkEnv.mainnet,
            requestedDeviceType: device,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(Scaffold).first);
    await tester.tap(
      find.text(
        SignersLocalizations.of(context).ledgerImportButton.toUpperCase(),
      ),
    );
    await tester.pump();
  }

  const dualInstructions =
      'Make sure your Ledger is unlocked with the Bitcoin app opened and '
      'Bluetooth enabled.';
  const usbInstructions =
      'Make sure your Ledger is unlocked with the Bitcoin app opened and '
      'connect it via USB.';

  testWidgets('a Bluetooth Ledger asks for Bluetooth while it scans', (
    tester,
  ) async {
    await startScanning(tester, SignerDevice.ledgerNanoX);
    expect(find.text(dualInstructions), findsOneWidget);
    expect(find.text(usbInstructions), findsNothing);
    expect(find.text('Scanning for Devices'), findsOneWidget);
    expect(find.byType(BullFadingLinearProgress), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a USB-only Ledger asks for USB while it scans', (tester) async {
    await startScanning(tester, SignerDevice.ledgerNanoSPlus);
    expect(find.text(usbInstructions), findsOneWidget);
    expect(find.text(dualInstructions), findsNothing);
    expect(find.text('Scanning for Devices'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final transport in LedgerConnectionType.values) {
    testWidgets('a Nano X connecting over ${transport.name} is named', (
      tester,
    ) async {
      await startScanning(tester, SignerDevice.ledgerNanoX);
      scanResult.complete(
        Ok([
          LedgerDeviceEntity(
            id: 'device-1',
            name: 'Nano X',
            connectionType: transport,
            deviceType: SignerDevice.ledgerNanoX,
          ),
        ]),
      );
      await tester.pump();
      expect(find.text('Connecting to Nano X'), findsOneWidget);
      expect(find.text('Scanning for Devices'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (failure, message, buttons) in [
    (
      const LedgerPermissionDeniedFailure() as LedgerFailure,
      'Bluetooth permissions are required to connect to Ledger devices.',
      ['Manage App Permissions', 'Try Again'],
    ),
    (
      const LedgerBluetoothUnavailableFailure(),
      'Bluetooth is unavailable. Turn on Bluetooth and try again.',
      ['Try Again'],
    ),
  ]) {
    testWidgets('${failure.runtimeType} is explained on the page', (
      tester,
    ) async {
      await startScanning(tester, SignerDevice.ledgerNanoX);
      scanResult.complete(Err(failure));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(find.byType(BullNotice), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Scanning for Devices'), findsNothing);
      for (final label in buttons) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
      }
      final manage = find.bySemanticsLabel('Manage App Permissions');
      expect(manage, buttons.length == 2 ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
