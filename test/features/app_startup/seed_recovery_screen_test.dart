import 'dart:convert';

import 'package:bb_mobile/features/app_startup/ui/seed_recovery_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final first = List.filled(12, 'alpha');
  final second = List.filled(24, 'bravo');
  final third = List.filled(12, 'charlie');

  test('reads the seed record with its word list', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      '__DEBUG_LOG__': 'log',
      'seed_0a1b2c3d': jsonEncode({
        'runtimeType': 'mnemonic',
        'mnemonicWords': first,
        'passphrase': null,
      }),
    }, failed);

    expect(parsed, {'seed_0a1b2c3d': first.join(' ')});
    expect(failed, isEmpty);
  });

  test('reads a bare fingerprint record holding a mnemonic string', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      '0A1B2C3D': jsonEncode({'mnemonic': second.join(' ')}),
    }, failed);

    expect(parsed, {'0A1B2C3D': second.join(' ')});
    expect(failed, isEmpty);
  });

  test('reads mainnet and testnet wallet records holding a mnemonic', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      '0a1b2c3d_bip84': jsonEncode({'mnemonic': first.join(' ')}),
      'tn::4e5f6a7b_bip84': jsonEncode({'mnemonic': '  ${third.join('  ')} '}),
    }, failed);

    expect(parsed, {
      '0a1b2c3d_bip84': first.join(' '),
      'tn::4e5f6a7b_bip84': third.join(' '),
    });
    expect(failed, isEmpty);
  });

  test('shows a phrase once, under its seed record', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      '0a1b2c3d': jsonEncode({'mnemonic': first.join(' ')}),
      '0a1b2c3d_bip84': jsonEncode({'mnemonic': first.join(' ')}),
      'seed_0a1b2c3d': jsonEncode({'mnemonicWords': first}),
      '4e5f6a7b_bip84': jsonEncode({'mnemonic': third.join(' ')}),
    }, failed);

    expect(parsed.keys, ['seed_0a1b2c3d', '4e5f6a7b_bip84']);
    expect(failed, isEmpty);
  });

  test('a watch-only wallet record is not a failed seed', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      '0a1b2c3d_bip84': jsonEncode({'mnemonic': '', 'xpub': 'xpub'}),
      '4e5f6a7b_bip84': jsonEncode({'xpub': 'xpub'}),
    }, failed);

    expect(parsed, isEmpty);
    expect(failed, isEmpty);
  });

  test('an unreadable record is reported and hides no other', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      'seed_0a1b2c3d': 'not json 123',
      'seed_4e5f6a7b': jsonEncode({'mnemonicWords': List.filled(5, 'delta')}),
      'seed_8c9d0e1f': jsonEncode({
        'mnemonicWords': [...first.take(11), 7],
      }),
      '0a1b2c3d': jsonEncode({'descriptor': 'wpkh'}),
      '4e5f6a7b_bip84': 'garbage',
      'seed_aaaaaaaa': jsonEncode({'mnemonicWords': third}),
    }, failed);

    expect(parsed, {'seed_aaaaaaaa': third.join(' ')});
    expect(failed, [
      'seed_0a1b2c3d',
      'seed_4e5f6a7b',
      'seed_8c9d0e1f',
      '0a1b2c3d',
      '4e5f6a7b_bip84',
    ]);
  });

  test('keeps the raw mnemonic fallback for seed records', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      'seed_0a1b2c3d': first.join(' '),
    }, failed);

    expect(parsed, {'seed_0a1b2c3d': first.join(' ')});
  });

  test('ignores entries that hold no recovery phrase', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      'securityKey': '123456',
      'exchange_api_key': jsonEncode({'apiKey': 'abc', 'note': 'one two'}),
      '__DEBUG_LOG__': jsonEncode({'mnemonic': first.join(' ')}),
    }, failed);

    expect(parsed, isEmpty);
    expect(failed, isEmpty);
  });

  test('finds a phrase under a record name it does not know', () {
    final failed = <String>[];
    final wallets = parseRecoveredWallets({
      'com.bullbitcoin.secrets/future/wallet': jsonEncode({
        'version': 3,
        'secret': {'words': second, 'passphrase': 'hunter2'},
      }),
      'legacy_wallet': jsonEncode({
        'inner': jsonEncode({'phrase': third.join(' ')}),
      }),
    }, failed);

    expect(wallets.map((w) => w.key), [
      'com.bullbitcoin.secrets/future/wallet',
      'legacy_wallet',
    ]);
    expect(wallets.first.words, second);
    expect(wallets.first.passphrase, 'hunter2');
    expect(wallets.last.phrase, third.join(' '));
    expect(failed, isEmpty);
  });

  test('keeps the passphrase of a seed record', () {
    final failed = <String>[];
    final wallets = parseRecoveredWallets({
      'seed_0a1b2c3d': jsonEncode({
        'runtimeType': 'mnemonic',
        'mnemonicWords': first,
        'passphrase': 'correct horse',
      }),
      'seed_4e5f6a7b': jsonEncode({
        'runtimeType': 'mnemonic',
        'mnemonicWords': first,
        'passphrase': null,
      }),
      '8c9d0e1f': jsonEncode({
        'mnemonic': third.join(' '),
        'password': 'old style',
      }),
    }, failed);

    expect(wallets.map((w) => (w.key, w.passphrase)), [
      ('seed_0a1b2c3d', 'correct horse'),
      ('seed_4e5f6a7b', ''),
      ('8c9d0e1f', 'old style'),
    ]);
    expect(failed, isEmpty);
  });

  test('reads a seed record stored as raw bytes', () {
    final failed = <String>[];
    final wallets = parseRecoveredWallets({
      'seed_0a1b2c3d': jsonEncode({
        'runtimeType': 'bytes',
        'bytes': List.generate(32, (i) => i),
      }),
      'seed_4e5f6a7b': jsonEncode({
        'runtimeType': 'bytes',
        'bytes': [1, 2, 300],
      }),
    }, failed);

    expect(wallets.single.key, 'seed_0a1b2c3d');
    expect(wallets.single.words, isEmpty);
    expect(
      wallets.single.seedHex,
      '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f',
    );
    expect(failed, ['seed_4e5f6a7b']);
  });
}
