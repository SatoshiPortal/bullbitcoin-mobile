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
import 'package:signers/src/ledger_flow/ui/screens/ledger_action_screen.dart';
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
        home: LedgerActionScreen(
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
      find.text(const LedgerAction.importWallet().getButtonText(context)),
    );
    await tester.pump();
  }

  testWidgets('a Bluetooth Ledger shows the searching icon while it scans', (
    tester,
  ) async {
    await startScanning(tester, SignerDevice.ledgerNanoX);
    expect(find.byIcon(Icons.bluetooth_searching), findsOneWidget);
    expect(find.byIcon(Icons.usb), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a USB-only Ledger shows the USB icon while it scans', (
    tester,
  ) async {
    await startScanning(tester, SignerDevice.ledgerNanoSPlus);
    expect(find.byIcon(Icons.usb), findsOneWidget);
    expect(find.byIcon(Icons.bluetooth_searching), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (transport, icon, other) in [
    (LedgerConnectionType.usb, Icons.usb, Icons.bluetooth_searching),
    (LedgerConnectionType.ble, Icons.bluetooth_searching, Icons.usb),
  ]) {
    testWidgets('a Nano X connecting over ${transport.name} shows its icon', (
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
      expect(find.textContaining('Nano X'), findsOneWidget);
      expect(find.byIcon(icon), findsOneWidget);
      expect(find.byIcon(other), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
