import 'package:ark_pages/ark_pages.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final language in ['ru', 'uk', 'bn']) {
    test('Ark plurals preserve the count in $language', () async {
      final loc = await ArkLocalizations.delegate.load(Locale(language));
      final messages = <String, String Function(int)>{
        'infoBlocks': loc.infoBlocks,
        'infoBlocksDays': (days) => loc.infoBlocksDays('…', days),
        'vtxosAboutHours': loc.vtxosAboutHours,
        'vtxosAboutDays': loc.vtxosAboutDays,
        'vtxosCount': loc.vtxosCount,
        'vtxosCountNextExpiry': (count) => loc.vtxosCountNextExpiry(count, '…'),
        'exitVtxoExpiresIn': loc.exitVtxoExpiresIn,
        'exitStepDelayBlocksLeft': loc.exitStepDelayBlocksLeft,
        'exitSummaryAll': loc.exitSummaryAll,
        'exitSummarySelected': loc.exitSummarySelected,
        'exitVtxoCount': loc.exitVtxoCount,
      };
      for (final count in [0, 1, 2, 3, 5, 11, 21, 22, 101, 111]) {
        for (final entry in messages.entries) {
          expect(
            entry.value(count),
            contains('$count'),
            reason: '$language ${entry.key}($count)',
          );
        }
        // The exact singular branch is allowed to say "the last day".
        if (count != 1) {
          expect(loc.vtxosRenewNote(count), contains('$count'));
        }
      }
    });
  }
}
