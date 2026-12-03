import 'package:bull_ui/src/payments/payment_node_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    const expected = {
      'bitcoin': (
        [(58.0, 281.5), (58.0, 325.5), (58.0, 369.5)],
        Offset(82, 236),
      ),
      'lightning': (
        [(83.1, 380.8), (49.2, 306.8), (124.9, 257.6)],
        Offset(172, 326),
      ),
      'liquid': (
        [(58.0, 358.8), (58.0, 272.2), (58.0, 189.5)],
        Offset(106, 410),
      ),
      'ark': ([(58.0, 231.9), (58.0, 256.2), (58.0, 280.5)], Offset(70, 398)),
      'boltz': (
        [(79.0, 371.0), (194.8, 315.5), (228.0, 264.0)],
        Offset(106, 320),
      ),
      'payjoin': (
        [(123.1, 382.4), (178.1, 382.4), (182.0, 226.5)],
        Offset(82, 320),
      ),
      'arkExit': (
        [(58.0, 209.5), (58.0, 295.5), (58.0, 357.5)],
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
        expect(rect.width, closeTo(index == 1 ? 34.8 : 29, .01));
        expect(rect.height, 9);
      }
    }
  });
}
