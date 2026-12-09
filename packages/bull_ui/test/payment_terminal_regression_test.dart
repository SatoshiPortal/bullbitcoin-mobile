import 'dart:io';

import 'package:bull_ui/src/animations/payment_node_layout.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    // Labels are measured with the face the painter draws; pin it to the
    // bundled Golos so the baselines do not depend on the host fallback.
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      'League Spartan',
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
  });

  test('terminal layout baselines', () {
    const labels = ['First', 'Second', 'Final'];
    final layouts = {
      'bitcoin': layoutBitcoin(count: 3, labels: labels),
      'lightning': layoutLightning(count: 3, incoming: false, labels: labels),
      'liquid': layoutLiquid(count: 3, labels: labels),
      'ark': layoutArk(count: 3, labels: labels),
      'boltz': layoutBoltz(count: 3, incoming: false, labels: labels),
      'payjoin': layoutPayjoin(count: 3, incoming: false, labels: labels),
      'arkExit': layoutArkExit(count: 3, labels: labels),
    };
    const expectedWidths = {'First': 29.0, 'Second': 41.0, 'Final': 29.0};
    const expected = {
      'bitcoin': (
        [(44.0, 369.5), (44.0, 325.5), (44.0, 281.5)],
        Offset(82, 236),
      ),
      'lightning': (
        [(83.1, 380.8), (43.0, 306.8), (124.9, 257.6)],
        Offset(172, 326),
      ),
      'liquid': (
        [(44.0, 358.8), (44.0, 272.2), (44.0, 189.5)],
        Offset(106, 410),
      ),
      'ark': ([(44.0, 231.9), (44.0, 256.2), (44.0, 280.5)], Offset(70, 398)),
      'boltz': (
        [(79.0, 371.0), (194.8, 315.5), (228.0, 264.0)],
        Offset(106, 320),
      ),
      'payjoin': (
        [(123.1, 382.4), (171.9, 382.4), (182.0, 226.5)],
        Offset(82, 320),
      ),
      'arkExit': (
        [(44.0, 209.5), (44.0, 295.5), (44.0, 357.5)],
        Offset(130, 368),
      ),
    };
    for (final entry in layouts.entries) {
      final baseline = expected[entry.key];
      expect(baseline, isNotNull);
      if (baseline == null) continue;
      final badge = placePaymentBadge(entry.value.ink);
      expect(badge.center, baseline.$2, reason: entry.key);
      expect(badge.size, 64, reason: entry.key);
      for (final (index, coordinate) in baseline.$1.indexed) {
        final rect = entry.value.labels[index];
        expect(rect.left, closeTo(coordinate.$1, .06), reason: entry.key);
        expect(rect.top, closeTo(coordinate.$2, .06), reason: entry.key);
        // Fixed widths of the pinned face (ceil(width) + 2), not the helper
        // that measured them; a box is never wider than its cap.
        expect(
          rect.width,
          closeTo(expectedWidths[labels[index]] ?? -1, .01),
          reason: entry.key,
        );
        expect(rect.width, lessThanOrEqualTo(100), reason: entry.key);
        expect(rect.height, 9);
      }
    }
  });
}
