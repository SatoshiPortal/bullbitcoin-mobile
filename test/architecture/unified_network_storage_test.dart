import 'dart:io';

import 'package:bb_mobile/init.dart';
import 'package:bb_mobile/storage_owner_manifest.dart';
import 'package:bull_payjoin/migration.dart';
import 'package:bull_recoverbull/migration.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swaps/migration.dart';

void main() {
  test('foreground and background share one owner per storage capability', () {
    expect(
      storageOwnerManifest,
      containsAll(<String>['swaps', 'order_swaps', 'payjoin', 'recoverbull']),
    );
    expect(
      storageOwnerManifest.where((owner) => owner.endsWith('_regtest')),
      isEmpty,
      reason: 'Network identity belongs inside each owner database, not in its filename',
    );
  });

  test(
    'the foreground composes only the four unified network participants',
    () {
      Never notOpened() =>
          throw StateError('The architecture test opens nothing');
      final boltz = BoltzCutover(
        file: File('swaps.sqlite'),
        standalone: File('boltz_swaps.sqlite'),
        executor: (_) => notOpened,
      );
      final payjoin = PayjoinCutover(
        file: File('payjoin.sqlite'),
        standalone: File('payjoin.sqlite'),
        executor: (_) => notOpened,
      );
      final participants = unifiedNetworkStorageParticipants(
        orderSwapsFile: File('order_swaps.sqlite'),
        boltz: boltz,
        payjoin: payjoin,
        recoverBull: RecoverBullCutover(
          file: File('recoverbull.sqlite'),
          standalone: File('recoverbull.sqlite'),
        ),
      );
      final owners = participants.map((participant) => participant.ownerId);

      expect(owners, hasLength(4));
      expect(owners.toSet(), hasLength(4));
      expect(owners.toSet(), <String>{
        'swaps',
        'order_swaps',
        'payjoin',
        'recoverbull',
      });
      expect(storageOwnerManifest, containsAll(owners));
    },
  );

  test('foreground and background open no legacy regtest database family', () {
    final forbidden = <RegExp>[
      RegExp(r'\b(?:swaps|payjoin|recoverbull)_regtest\b'),
      RegExp('instanceName\\s*:\\s*[\'"]regtest[\'"]'),
      RegExp(
        r'(?:boltz_swaps_regtest|payjoin-regtest|recoverbull-regtest)\.sqlite',
      ),
    ];
    for (final path in [
      'lib/init.dart',
      'lib/locator.dart',
      'lib/wallet_inventory_setup.dart',
      'lib/background_bootstrap.dart',
    ]) {
      final source = File(path).readAsStringSync();
      for (final pattern in forbidden) {
        expect(
          source.contains(pattern),
          isFalse,
          reason: '$path must not open the retired family matching $pattern',
        );
      }
    }
  });
}
