import 'package:signers_pages/signers_pages.dart';
import 'package:primitives/primitives.dart' show ScriptType;

/// Not a bech32 string: a signer could not verify it against a device, and a
/// test checks that it never carries a valid checksum.
const signerFixtureAddress = 'bc1qfixtureaddressonly';

/// A pairing code that cannot match a device screen.
const signerFixturePairingCode = 'DEMO 0000';

/// The Ledger the connecting stage names.
const signerFixtureLedgerName = 'Nano X';

/// One registered BitBox variant: a fixed observation of the operation.
final class BitBoxFixture {
  final BitBoxStage stage;
  final ScriptType scriptType;
  final BitBoxProblem? problem;

  const BitBoxFixture(
    this.stage, {
    this.scriptType = ScriptType.bip84,
    this.problem,
  });
}

/// One registered Ledger variant: a fixed observation of the operation.
final class LedgerFixture {
  final LedgerStage stage;
  final ScriptType scriptType;
  final LedgerProblem? problem;

  const LedgerFixture(
    this.stage, {
    this.scriptType = ScriptType.bip84,
    this.problem,
  });
}

/// The variants of the BitBox operations, in the order the viewer lists them.
const bitBoxFixtures = <String, BitBoxFixture>{
  'initial': BitBoxFixture(BitBoxStage.initial),
  'initial-nested-segwit': BitBoxFixture(
    BitBoxStage.initial,
    scriptType: ScriptType.bip49,
  ),
  'scanning': BitBoxFixture(BitBoxStage.scanning),
  'connecting': BitBoxFixture(BitBoxStage.connecting),
  'processing': BitBoxFixture(BitBoxStage.processing),
  'password': BitBoxFixture(BitBoxStage.password),
  'pairing': BitBoxFixture(BitBoxStage.pairingCode),
  'address-verification': BitBoxFixture(BitBoxStage.addressVerification),
  'success': BitBoxFixture(BitBoxStage.success),
  'error': BitBoxFixture(
    BitBoxStage.error,
    problem: BitBoxProblem.noDevicesFound,
  ),
  'error-permission-denied': BitBoxFixture(
    BitBoxStage.error,
    problem: BitBoxProblem.permissionDenied,
  ),
};

/// The variants of the Ledger operations, in the order the viewer lists them.
const ledgerFixtures = <String, LedgerFixture>{
  'initial': LedgerFixture(LedgerStage.initial),
  'initial-nested-segwit': LedgerFixture(
    LedgerStage.initial,
    scriptType: ScriptType.bip49,
  ),
  'initial-legacy': LedgerFixture(
    LedgerStage.initial,
    scriptType: ScriptType.bip44,
  ),
  'scanning': LedgerFixture(LedgerStage.scanning),
  'connecting': LedgerFixture(LedgerStage.connecting),
  'processing': LedgerFixture(LedgerStage.processing),
  'success': LedgerFixture(LedgerStage.success),
  'error': LedgerFixture(
    LedgerStage.error,
    problem: LedgerProblem.noDevicesFound,
  ),
  'error-permission-denied': LedgerFixture(
    LedgerStage.error,
    problem: LedgerProblem.permissionDenied,
  ),
  'error-bluetooth-off': LedgerFixture(
    LedgerStage.error,
    problem: LedgerProblem.bluetoothUnavailable,
  ),
};

/// The variant that shows each wallet type as chosen on the initial page.
const signerScriptTypeVariants = <ScriptType, String>{
  ScriptType.bip84: 'initial',
  ScriptType.bip49: 'initial-nested-segwit',
  ScriptType.bip44: 'initial-legacy',
};

/// One registered PSBT handoff variant: what the signer device offers.
final class ShowPsbtFixture {
  final bool qr;
  final bool nfc;
  final bool instructions;

  const ShowPsbtFixture({
    required this.qr,
    required this.nfc,
    required this.instructions,
  });
}

/// The variants of the PSBT handoff, in the order the viewer lists them.
const showPsbtFixtures = <String, ShowPsbtFixture>{
  'coldcard-q': ShowPsbtFixture(qr: true, nfc: true, instructions: true),
  'jade': ShowPsbtFixture(qr: true, nfc: false, instructions: true),
  'no-device': ShowPsbtFixture(qr: false, nfc: false, instructions: false),
};

/// Deliberately not a transaction or something a signer could sign.
const signerFixtureQrData = 'ATLAS-PREVIEW';
