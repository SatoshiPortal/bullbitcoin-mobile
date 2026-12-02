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

  test('ignores entries that are not wallet records', () {
    final failed = <String>[];
    final parsed = parseRecoveredSeeds({
      'securityKey': '123456',
      'swap_abc': jsonEncode({'mnemonic': first.join(' ')}),
      '__DEBUG_LOG__': jsonEncode({'mnemonic': first.join(' ')}),
    }, failed);

    expect(parsed, isEmpty);
    expect(failed, isEmpty);
  });
}
