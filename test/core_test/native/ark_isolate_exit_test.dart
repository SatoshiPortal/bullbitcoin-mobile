import 'dart:io';
import 'dart:isolate';

import 'package:ark/ark.dart';
// ignore: implementation_imports
import 'package:ark/src/data/ark_native_session.dart';
// ignore: implementation_imports
import 'package:ark/src/data/scuttle_native_opener.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:rust_bindings/rust_bindings.dart';

final class _Stages implements ArkStageRunner {
  @override
  Future<T> run<T>(String name, Future<T> Function() stage) => stage();
}

/// Reaches the Ark library and back: it refuses the co-signer key before opening anything.
Future<void> _refusedOpen() async {
  final directory = Directory.systemTemp.createTempSync('ark-isolate-');
  try {
    await const ScuttleNativeOpener(
      cosigners: ['not a key'],
      minimumCosigners: 1,
    ).open(
      config: ArkAccountConfig(
        id: ArkAccountId(
          parent: Fingerprint('1234abcd'),
          network: BitcoinNetwork.regtest,
          serverIdentity: 'server',
        ),
        arkUrl: Uri.parse('http://127.0.0.1:1'),
        primaryEsploraUrl: Uri.parse('http://127.0.0.1:1'),
        renewalThresholdBlocks: 144,
      ),
      datadir: '${directory.path}/native',
      mnemonic: '${'abandon ' * 11}about',
      childFingerprint: Fingerprint('73c5da0a'),
      chainSource: Uri.parse('http://127.0.0.1:1'),
      create: true,
      expectedFingerprint: null,
      nativePreviouslyAdmitted: false,
      onNativeAdmission: () {},
      stages: _Stages(),
      onOnchainOpened: () {},
      onOpened: (_, _) {},
    );
  } on Object {
    return;
  } finally {
    directory.deleteSync(recursive: true);
  }
  throw StateError('The co-signer key must be refused');
}

void main() {
  test(
    'Ark still answers after a background isolate that used it exits',
    () async {
      // The app starts another native library first, in this isolate only.
      await BullSdk.init();
      await _refusedOpen();
      await Isolate.run(_refusedOpen);
      // The isolate's native finalizers run as it shuts down, after its result.
      await Future<void>.delayed(const Duration(seconds: 1));
      await _refusedOpen().timeout(const Duration(seconds: 20));
    },
  );
}
