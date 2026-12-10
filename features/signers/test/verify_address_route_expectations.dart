import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:signers/signers.dart' show SignerDevice;
import 'package:signers/src/bitbox_flow/ui/views/bitbox_action_view.dart';
import 'package:signers/src/ledger_flow/ui/views/ledger_action_view.dart';

void expectVerifyAddressRequest(
  WidgetTester tester, {
  required NetworkEnv network,
  required String address,
  required String derivationPath,
  required SignerDevice requestedDeviceType,
}) {
  final request = requestedDeviceType == SignerDevice.bitbox02
      ? tester.widget<BitBoxActionView>(find.byType(BitBoxActionView))
      : tester.widget<LedgerActionView>(find.byType(LedgerActionView));
  final (
    actualNetwork,
    actualAddress,
    actualPath,
    actualDevice,
  ) = switch (request) {
    BitBoxActionView(:final parameters) => (
      parameters.network,
      parameters.address,
      parameters.derivationPath,
      parameters.requestedDeviceType,
    ),
    LedgerActionView(:final parameters) => (
      parameters.network,
      parameters.address,
      parameters.derivationPath,
      parameters.requestedDeviceType,
    ),
    _ => throw StateError('Expected a mounted hardware verification screen'),
  };

  expect(actualNetwork, network);
  expect(actualAddress, address);
  expect(actualPath, derivationPath);
  expect(actualDevice, requestedDeviceType);
}
