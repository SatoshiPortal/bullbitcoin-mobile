import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hashcover/hashcover.dart';

void main() {
  const phrase =
      'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

  test('shrincsPublicKeyHex returns 96 lowercase hex chars stably and statefulCapacity is 256', () async {
    await HashcoverCore.init();
    final dir1 = Directory.systemTemp.createTempSync('hc_test1_');
    final dir2 = Directory.systemTemp.createTempSync('hc_test2_');
    addTearDown(() {
      dir1.deleteSync(recursive: true);
      dir2.deleteSync(recursive: true);
    });
    final w1 = await HashcoverWallet.open(
      mnemonic: phrase,
      passphrase: null,
      network: HashcoverNetwork.regtest,
      dataDir: (Directory('${dir1.path}/d')..createSync()).path,
      stateDir: (Directory('${dir1.path}/s')..createSync()).path,
    );
    final w2 = await HashcoverWallet.open(
      mnemonic: phrase,
      passphrase: null,
      network: HashcoverNetwork.regtest,
      dataDir: (Directory('${dir2.path}/d')..createSync()).path,
      stateDir: (Directory('${dir2.path}/s')..createSync()).path,
    );
    addTearDown(() {
      w1.dispose();
      w2.dispose();
    });

    final key1 = await w1.shrincsPublicKeyHex();
    final key2 = await w2.shrincsPublicKeyHex();
    expect(key1, matches(RegExp(r'^[0-9a-f]{96}$')));
    expect(key1, key2);
    expect(await w1.statefulCapacity(), BigInt.from(256));
  });
}
