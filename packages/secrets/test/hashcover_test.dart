import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hashcover/hashcover.dart';
import 'package:primitives/primitives.dart' show Result;
import 'package:secrets/secrets.dart';

import 'fake_secure_storage_platform.dart';
import 'result_helpers.dart';

void main() {
  final en = '${'abandon ' * 11}about'.split(' ');
  final fr = 'crucial million voyage sentence mobile suspect double minute virus noble junior wagon'
      .split(' ');
  Secrets s(FakeSecureStoragePlatform p) => Secrets(
    authority: unlockedSessionAuthority(),
    scratchDirectory: () async => Directory.systemTemp.path,
  )..let((_) => p.install());
  Future<Result<HashcoverWallet, SecretFailure>> open(Secret sec) {
    final r = Directory.systemTemp.createTempSync('hc_');
    addTearDown(() => r.deleteSync(recursive: true));
    return sec.hashcover.wallet(
      network: HashcoverNetwork.regtest,
      dataDir: (Directory('${r.path}/d')..createSync()).path,
      stateDir: (Directory('${r.path}/s')..createSync()).path,
    );
  }

  void clean(SecretFailure f, List<String> words) => expect(
    words.any((w) => '$f ${f.logMessage}'.toLowerCase().contains(w)),
    isFalse,
  );

  test('opens regtest deterministically with bcrt1z address and honours passphrase', () async {
    final sec = ok(
      await s(FakeSecureStoragePlatform())
          .import(words: en, language: Language.english),
    );
    final addr = await ok(await open(sec)).nextAddress();
    expect(addr, startsWith('bcrt1z'));
    expect(await ok(await open(sec)).nextAddress(), addr);
    final pass = ok(
      await s(FakeSecureStoragePlatform())
          .import(words: en, language: Language.english, passphrase: 'TREZOR'),
    );
    expect(await ok(await open(pass)).nextAddress(), isNot(addr));
  });

  test(
    'non-English phrase returns fixed failure and never leaks words',
    () async {
      final store = FakeSecureStoragePlatform();
      final sec = s(store);
      final f1 = err(
        await open(ok(await sec.import(words: fr, language: Language.french))),
      );
      expect(f1, isA<UseSecretFailure>());
      expect(f1.logMessage, 'FormatException');
      clean(f1, fr);
      final enSec = ok(await sec.import(words: en, language: Language.english));
      store.locked = true;
      final f2 = err(await open(enSec));
      expect(f2, isA<KeystoreLockedFailure>());
      clean(f2, en);
    },
  );

  test('sign delegates mnemonic and passphrase without network and fails closed when locked', () async {
    final store = FakeSecureStoragePlatform();
    final sec = s(store);
    final handle = ok(
      await sec.import(
        words: en,
        language: Language.english,
        passphrase: 'TREZOR',
      ),
    );
    final wallet = _FakeSigningWallet();
    final prepared = _FakePreparedSend();
    final reservation = _FakeReservation();
    final signed = ok(
      await handle.hashcover.sign(
        wallet: wallet,
        prepared: prepared,
        reservation: reservation,
      ),
    );
    expect(signed.rawTxHex, 'deadbeef');
    expect(signed.txid, 'tx123');
    expect(wallet.lastPrepared, same(prepared));
    expect(wallet.lastReservation, same(reservation));
    expect(wallet.lastMnemonic, en.join(' '));
    expect(wallet.lastPassphrase, 'TREZOR');

    store.locked = true;
    final locked = err(
      await handle.hashcover.sign(wallet: wallet, prepared: prepared),
    );
    expect(locked, isA<KeystoreLockedFailure>());
    clean(locked, en);
  });
}

class _FakePreparedSend extends Fake implements PreparedSend {}

class _FakeReservation extends Fake implements CounterReservation {}

class _FakeSigningWallet extends Fake implements HashcoverWallet {
  PreparedSend? lastPrepared;
  CounterReservation? lastReservation;
  String? lastMnemonic;
  String? lastPassphrase;

  @override
  Future<SignedTransaction> sign({
    required PreparedSend prepared,
    CounterReservation? reservation,
    required String mnemonic,
    String? passphrase,
  }) async {
    lastPrepared = prepared;
    lastReservation = reservation;
    lastMnemonic = mnemonic;
    lastPassphrase = passphrase;
    return const SignedTransaction(rawTxHex: 'deadbeef', txid: 'tx123');
  }
}

extension<T> on T {
  void let(void Function(T) f) => f(this);
}
