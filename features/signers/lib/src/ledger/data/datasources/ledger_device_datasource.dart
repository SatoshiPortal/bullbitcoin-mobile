import 'package:primitives/primitives.dart' show ScriptType;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:signers/src/signer_device.dart';
import 'package:signers/src/ledger/data/models/ledger_device_model.dart';
import 'package:signers/src/ledger/domain/entities/ledger_device_entity.dart';
import 'package:signers/src/ledger/data/ledger_exception.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:convert/convert.dart' as convert;
import 'package:flutter/foundation.dart';
import 'package:ledger_bitcoin/ledger_bitcoin.dart';
// ignore: implementation_imports
import 'package:ledger_bitcoin/src/psbt/map_extension.dart';
// ignore: implementation_imports
import 'package:ledger_bitcoin/src/utils/buffer_reader.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sync/sync.dart' show decodeBitcoinPsbt;

import 'ledger_ble_scanner.dart';

typedef _ConnectionLease = ({String key, Object token});

class LedgerDeviceDatasource {
  LedgerInterface? _ledgerBle;
  LedgerInterface? _ledgerUsb;
  LedgerDevice? _cachedDevice;
  LedgerConnection? _cachedConnection;
  int _generation = 0;
  _ConnectionLease? _connectionLease;
  Future<void> Function()? _cancelScan;
  void Function()? _abandonBluetoothWait;

  /// How long to wait for an unknown Bluetooth state (the iOS permission
  /// prompt) to settle before giving up.
  @visibleForTesting
  Duration bluetoothSettleTimeout = const Duration(seconds: 30);

  // USB owns a process-wide handle; BLE owns one handle per device ID.
  // Keep leases until outstanding opens and late disconnects complete.
  static final _connectionLeases = <String, Object>{};

  /// Resolves the Bluetooth state before scanning. On iOS the first query
  /// shows the system permission prompt and the state stays unknown until the
  /// user answers it, so an unsettled state is awaited rather than failed.
  /// A state that never settles, or a wait abandoned by a newer scan or a
  /// disconnect, ends as "device not found": nothing shows Bluetooth is off.
  Future<void> _ensureBluetoothReady(int generation) async {
    var state = await UniversalBle.getBluetoothAvailabilityState();
    if (_isUnsettled(state)) {
      final settled = await _awaitSettledBluetooth();
      if (settled == null) throw const DeviceNotFoundLedgerException();
      state = settled;
    }
    if (generation != _generation) {
      throw const DeviceNotFoundLedgerException();
    }
    switch (state) {
      case AvailabilityState.poweredOn:
        return;
      case AvailabilityState.unauthorized:
        throw const PermissionDeniedLedgerException();
      case AvailabilityState.poweredOff || AvailabilityState.unsupported:
        throw const BluetoothUnavailableLedgerException();
      case AvailabilityState.unknown || AvailabilityState.resetting:
        throw const DeviceNotFoundLedgerException();
    }
  }

  static bool _isUnsettled(AvailabilityState state) =>
      state == AvailabilityState.unknown ||
      state == AvailabilityState.resetting;

  /// Waits for a settled state; null when it times out or [dispose] or a
  /// disconnect abandons the wait.
  Future<AvailabilityState?> _awaitSettledBluetooth() {
    final settled = Completer<AvailabilityState?>();
    void finish(AvailabilityState? state) {
      if (!settled.isCompleted) settled.complete(state);
    }

    final subscription = UniversalBle.availabilityStream.listen((state) {
      if (!_isUnsettled(state)) finish(state);
    });
    final timer = Timer(bluetoothSettleTimeout, () {
      log.warning('Ledger Bluetooth availability wait timed out');
      finish(null);
    });
    void abandon() => finish(null);
    _abandonBluetoothWait = abandon;
    return settled.future.whenComplete(() async {
      timer.cancel();
      if (identical(_abandonBluetoothWait, abandon)) {
        _abandonBluetoothWait = null;
      }
      await subscription.cancel();
    });
  }

  Future<List<LedgerDeviceModel>> scanDevices({
    Duration scanDuration = const Duration(seconds: 60),
    SignerDevice? deviceType,
  }) async {
    final cleanup = dispose();
    final generation = _generation;
    await cleanup;
    if (generation != _generation) {
      throw const DeviceNotFoundLedgerException();
    }

    final ledgerDeviceType = deviceType != null
        ? convertToLedgerDeviceType(deviceType)
        : null;
    final needsBluetooth =
        ledgerDeviceType == null || !ledgerDeviceType.usbOnly;
    if (needsBluetooth) {
      if (Platform.isAndroid) {
        final bluetoothConnectStatus = await Permission.bluetoothConnect
            .request();
        final bluetoothScanStatus = await Permission.bluetoothScan.request();

        if (!bluetoothConnectStatus.isGranted ||
            !bluetoothScanStatus.isGranted) {
          throw const PermissionDeniedLedgerException();
        }
      }

      await _ensureBluetoothReady(generation);
    }

    if (generation != _generation) {
      throw const DeviceNotFoundLedgerException();
    }
    if (needsBluetooth) {
      _ledgerBle = LedgerInterface.ble(
        onPermissionRequest: (_) async {
          final Map<Permission, PermissionStatus> statuses = await [
            Permission.bluetoothScan,
            Permission.bluetoothConnect,
          ].request();

          return statuses.values.where((status) => status.isDenied).isEmpty;
        },
        bleOptions: BluetoothOptions(maxScanDuration: scanDuration),
      );
    }

    if (!Platform.isIOS) {
      _ledgerUsb = LedgerInterface.usb();
    }

    final devices = <LedgerDevice>[];
    final completer = Completer<void>();
    StreamSubscription<LedgerDevice>? bleScanSubscription;

    final ledgerBle = _ledgerBle;
    if (needsBluetooth && ledgerBle != null) {
      bleScanSubscription = LedgerBleScanner.scan().listen(
        (device) {
          if (ledgerDeviceType != null &&
              device.deviceInfo != ledgerDeviceType) {
            return;
          }
          devices.add(device);
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onError: (error) {
          if (!completer.isCompleted) {
            completer.completeError(error as Object);
          }
        },
      );
    }

    StreamSubscription<LedgerDevice>? usbScanSubscription;

    final ledgerUsb = _ledgerUsb;
    if (ledgerUsb != null) {
      usbScanSubscription = ledgerUsb.scan().listen(
        (device) {
          if (ledgerDeviceType != null &&
              device.deviceInfo != ledgerDeviceType) {
            return;
          }
          devices.add(device);
          if (!completer.isCompleted) {
            completer.complete();
          }
        },
        onError: (error) {
          if (!completer.isCompleted) {
            completer.completeError(error as Object);
          }
        },
      );
    }

    final scanClosed = Completer<void>();
    Future<void> cancelScan() async {
      if (!completer.isCompleted) completer.complete();
      await scanClosed.future;
    }

    _cancelScan = cancelScan;
    try {
      await completer.future.timeout(scanDuration);
    } on TimeoutException {
      // Timeout is expected if no device found
    } finally {
      try {
        try {
          await bleScanSubscription?.cancel();
        } finally {
          await usbScanSubscription?.cancel();
        }
      } finally {
        if (identical(_cancelScan, cancelScan)) _cancelScan = null;
        scanClosed.complete();
      }
    }

    final deviceModels = devices.map((device) {
      return LedgerDeviceModel.fromLedgerDevice(device);
    }).toList();

    if (generation != _generation) {
      throw const DeviceNotFoundLedgerException();
    }
    if (devices.length == 1) {
      _cachedDevice = devices.first;
    }
    return deviceModels;
  }

  LedgerInterface? _transport(LedgerConnectionType type) => switch (type) {
    LedgerConnectionType.ble => _ledgerBle,
    LedgerConnectionType.usb => _ledgerUsb,
  };

  Future<LedgerDeviceModel> connectDevice(LedgerDeviceModel device) async {
    final generation = ++_generation;
    await _disconnectCurrentConnection();
    final cachedDevice = _cachedDevice;
    if (generation != _generation ||
        cachedDevice == null ||
        cachedDevice.id != device.id) {
      throw const DeviceNotFoundLedgerException();
    }
    final transport = _transport(device.connectionType);
    if (transport == null) {
      throw const ConnectionTypeNotInitializedLedgerException();
    }
    bool isCurrent() =>
        generation == _generation &&
        identical(_cachedDevice, cachedDevice) &&
        identical(_transport(device.connectionType), transport);

    final usb = device.connectionType == LedgerConnectionType.usb;
    final attempts = usb ? 5 : 1;
    for (var attempt = 0; attempt < attempts; attempt++) {
      // Recheck after every retry delay; neither a disposed transport nor a
      // replacement scan may lend its device to this operation.
      if (!isCurrent()) throw const DeviceNotFoundLedgerException();
      final leaseKey = usb ? 'usb' : 'ble:${device.id}';
      if (_connectionLeases.containsKey(leaseKey)) {
        throw const NoActiveConnectionLedgerException();
      }
      final lease = (key: leaseKey, token: Object());
      _connectionLeases[lease.key] = lease.token;
      var active = true;
      Future<LedgerConnection> open() async {
        try {
          final connection = await transport.connect(cachedDevice);
          if (!active || !isCurrent()) {
            await _closeConnection(connection, lease);
            throw const DeviceNotFoundLedgerException();
          }
          return connection;
        } catch (_) {
          _releaseLease(lease);
          rethrow;
        }
      }

      try {
        final pending = open();
        final connection = await (usb
            ? pending.timeout(const Duration(seconds: 10))
            : pending);
        if (!isCurrent()) {
          await _closeConnection(connection, lease);
          throw const DeviceNotFoundLedgerException();
        }
        _cachedConnection = connection;
        _connectionLease = lease;
        return device;
      } catch (_) {
        active = false;
        if (!isCurrent()) throw const DeviceNotFoundLedgerException();
        // A timed-out native open is not cancelled by Future.timeout. Refuse
        // overlapping opens until its late completion has been cleaned up.
        if (attempt == attempts - 1 ||
            identical(_connectionLeases[lease.key], lease.token)) {
          rethrow;
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      } finally {
        active = false;
      }
    }
    throw const NoActiveConnectionLedgerException();
  }

  static void _releaseLease(_ConnectionLease? lease) {
    if (lease != null && identical(_connectionLeases[lease.key], lease.token)) {
      _connectionLeases.remove(lease.key);
    }
  }

  Future<void> _closeConnection(
    LedgerConnection connection,
    _ConnectionLease? lease,
  ) async {
    try {
      await connection.disconnect();
    } finally {
      _releaseLease(lease);
    }
  }

  LedgerConnection _getSdkConnection(LedgerDeviceModel device) {
    final connection = _cachedConnection;
    if (connection == null) {
      throw const NoActiveConnectionLedgerException();
    }

    final cachedDevice = _cachedDevice;
    if (cachedDevice == null || cachedDevice.id != device.id) {
      throw const DeviceMismatchLedgerException();
    }

    return connection;
  }

  BitcoinLedgerApp _createBitcoinApp(
    LedgerConnection connection,
    ScriptType scriptType,
    String derivationPath,
  ) {
    switch (scriptType) {
      case ScriptType.bip84:
        return BitcoinLedgerApp.nativeSegwit(
          connection,
          derivationPath: derivationPath,
        );
      case ScriptType.bip49:
        return BitcoinLedgerApp.nestedSegwit(
          connection,
          derivationPath: derivationPath,
        );
      case ScriptType.bip44:
        return BitcoinLedgerApp.legacy(
          connection,
          derivationPath: derivationPath,
        );
    }
  }

  Future<String> getXpub(
    LedgerDeviceModel device, {
    required String derivationPath,
    required ScriptType scriptType,
  }) async {
    final sdkConnection = _getSdkConnection(device);
    final bitcoinApp = _createBitcoinApp(
      sdkConnection,
      scriptType,
      derivationPath,
    );

    return await bitcoinApp.getXPubKey(
      derivationPath: derivationPath,
      displayPublicKey: false,
    );
  }

  Future<String> getMasterFingerprint(LedgerDeviceModel device) async {
    final sdkConnection = _getSdkConnection(device);
    final bitcoinApp = BitcoinLedgerApp(sdkConnection);
    final fingerprint = await bitcoinApp.getMasterFingerprint();
    return fingerprint.map((b) => b.toRadixString(16).padLeft(2, '0')).join('');
  }

  Future<String> signPsbt(
    LedgerDeviceModel device, {
    required String psbt,
    required String derivationPath,
    required ScriptType scriptType,
  }) async {
    final sdkConnection = _getSdkConnection(device);

    final decodedPsbt = base64.decode(psbt);
    final psbtV2 = PsbtV2();
    await psbtV2.deserializeV0(decodedPsbt);

    final bitcoinApp = _createBitcoinApp(
      sdkConnection,
      scriptType,
      derivationPath,
    );

    final rawHex = await bitcoinApp.signPsbt(psbt: psbtV2);
    final finalizedTx = convert.hex.encode(rawHex);

    return finalizedTx;
  }

  Future<bool> verifyAddress(
    LedgerDeviceModel device, {
    required String address,
    required String derivationPath,
    required ScriptType scriptType,
  }) async {
    final sdkConnection = _getSdkConnection(device);
    final bitcoinApp = _createBitcoinApp(
      sdkConnection,
      scriptType,
      derivationPath,
    );
    final verifiedAddress = await bitcoinApp.getAccounts(
      accountsDerivationPath: derivationPath,
      display: true,
    );

    return verifiedAddress.first == address;
  }

  Future<void> disconnectConnection(LedgerDeviceModel device) async {
    _generation++;
    _abandonBluetoothWait?.call();
    await _disconnectCurrentConnection();
  }

  Future<void> _disconnectCurrentConnection() async {
    final connection = _cachedConnection;
    final lease = _connectionLease;
    _cachedConnection = null;
    _connectionLease = null;
    if (connection != null) {
      try {
        await _closeConnection(connection, lease);
      } catch (e) {
        log.warning('Error disconnecting Ledger device', error: e.runtimeType);
      }
    }
  }

  Future<void> dispose() async {
    _generation++;
    _abandonBluetoothWait?.call();
    _cachedDevice = null;
    _ledgerBle = null;
    _ledgerUsb = null;
    await _cancelScan?.call();
    await _disconnectCurrentConnection();
  }
}

extension PsbtSigner on PsbtV2 {
  Future<void> deserializeV0(Uint8List psbt) async {
    final bufferReader = BufferReader(psbt);
    if (!listEquals(
      bufferReader.readSlice(5),
      Uint8List.fromList([0x70, 0x73, 0x62, 0x74, 0xff]),
    )) {
      throw const InvalidMagicBytesLedgerException();
    }
    while (_readKeyPair(globalMap, bufferReader)) {}

    // Throws a FormatException when the decoder refuses the PSBT.
    final tx = decodeBitcoinPsbt(base64.encode(psbt));

    setGlobalInputCount(tx.inputs.length);
    setGlobalOutputCount(tx.outputs.length);
    setGlobalTxVersion(tx.version);

    for (var i = 0; i < getGlobalInputCount(); i++) {
      inputMaps.insert(i, <String, Uint8List>{});
      while (_readKeyPair(inputMaps[i], bufferReader)) {}
      final input = tx.inputDetails[i];
      setInputOutputIndex(i, input.outpoint.vout);

      setInputPreviousTxId(
        i,
        Uint8List.fromList(
          convert.hex.decode(input.outpoint.txId).reversed.toList(),
        ),
      );

      setInputSequence(i, input.sequence);
    }
    for (var i = 0; i < getGlobalOutputCount(); i++) {
      outputMaps.insert(i, <String, Uint8List>{});
      while (_readKeyPair(outputMaps[i], bufferReader)) {}
      final output = tx.outputs[i];
      setOutputAmount(i, output.valueSat);
      setOutputScript(i, Uint8List.fromList(output.scriptPubkey));
    }
  }

  bool _readKeyPair(Map<String, Uint8List> map, BufferReader bufferReader) {
    final keyLen = bufferReader.readVarInt();
    if (keyLen == 0) return false;

    final keyType = bufferReader.readUInt8();
    final keyData = bufferReader.readSlice(keyLen - 1);
    final value = bufferReader.readVarSlice();

    map.set(keyType, keyData, value);
    return true;
  }
}
