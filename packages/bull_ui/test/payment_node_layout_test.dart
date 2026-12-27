import 'dart:math' as math;
import 'dart:ui';

import 'package:bull_ui/src/animations/payment_node_layout.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';

const _long = ['Lockup sent', 'Boltz lockup', 'Claim broadcast', 'Completed'];

/// Whether [stroke] passes through [box], sampled every 2 canvas units.
bool _crosses(List<Offset> stroke, Rect box) {
  final length = polylineLength(stroke);
  for (var d = 0.0; d <= length; d += 2) {
    if (box.contains(polylinePoint(stroke, d))) return true;
  }
  return false;
}

/// Every label stays in the frame and clear of the brackets, every drawn
/// stroke, every obstacle, every node and every other label.
void _expectClean(PaymentNodeLayout layout, String reason) {
  final boxes = [
    for (final r in layout.labels)
      if (!r.isEmpty) r,
  ];
  for (var i = 0; i < boxes.length; i++) {
    final r = boxes[i];
    // The frame edge is inclusive: a label may sit flush against it.
    final frame = paymentFrame.inflate(.001);
    expect(frame.contains(r.topLeft), isTrue, reason: '$reason $r');
    expect(frame.contains(r.bottomRight), isTrue, reason: '$reason $r');
    for (final b in paymentBrackets) {
      expect(r.overlaps(b), isFalse, reason: '$reason label $r vs bracket $b');
    }
    for (final o in layout.obstacles) {
      expect(r.overlaps(o), isFalse, reason: '$reason label $r vs obstacle $o');
    }
    for (final s in layout.strokes) {
      expect(_crosses(s, r), isFalse, reason: '$reason label $r crossed');
    }
    for (var j = 0; j < layout.nodes.length; j++) {
      final node = Rect.fromCenter(
        center: layout.nodes[j],
        width: 12,
        height: 12,
      );
      expect(r.overlaps(node), isFalse, reason: '$reason label $r vs node $j');
    }
    for (var j = i + 1; j < boxes.length; j++) {
      expect(
        r.inflate(1).overlaps(boxes[j]),
        isFalse,
        reason: '$reason labels $r and ${boxes[j]}',
      );
    }
  }
}

void main() {
  for (final incoming in [false, true]) {
    for (final n in [2, 3, 4]) {
      final labels = _long.take(n).toList();
      test('lightning $n nodes incoming=$incoming', () {
        _expectClean(
          layoutLightning(count: n, incoming: incoming, labels: labels),
          'lightning',
        );
      });
      test('ark $n nodes', () {
        _expectClean(layoutArk(count: n, labels: labels), 'ark');
      });
      test('bitcoin $n nodes', () {
        _expectClean(layoutBitcoin(count: n, labels: labels), 'bitcoin');
      });
      test('liquid $n nodes', () {
        _expectClean(layoutLiquid(count: n, labels: labels), 'liquid');
      });
    }
  }

  const refunded = [
    'SENDING LOCKUP',
    'LOCKUP SENT',
    'FAILED',
    'REFUND IN PROGRESS',
    'REFUNDED',
  ];
  for (final incoming in [false, true]) {
    test('a refunded swap keeps its five statuses clean ($incoming)', () {
      _expectClean(
        layoutSwap(count: 5, incoming: incoming, labels: refunded),
        'swap',
      );
      _expectClean(
        layoutLightning(count: 5, incoming: incoming, labels: refunded),
        'lightning',
      );
    });
  }

  test('paid value travels up the statuses, received value comes down', () {
    final paid = layoutSwap(count: 4, labels: _long).nodes;
    expect(paid.first.dy, greaterThan(paid.last.dy));
    final received = layoutLightning(
      count: 2,
      incoming: true,
      labels: _long.take(2).toList(),
    ).nodes;
    expect(received.first.dy, lessThan(received.last.dy));
  });

  for (final n in [2, 3, 4]) {
    test('ark exit $n nodes', () {
      final layout = layoutArkExit(count: n, labels: _long.take(n).toList());
      expect(layout.nodes, hasLength(4));
      _expectClean(layout, 'ark exit');
    });
  }

  group('bitcoin labels stay clear of the cube', () {
    const sets = [
      ['PAYMENT DETECTED', 'CONFIRMED'],
      ['SIGNING', 'BROADCASTED', 'CONFIRMED'],
      ['PAYMENT DETECTED', 'BROADCASTED', 'CONFIRMED', 'COMPLETED'],
    ];
    for (final labels in sets) {
      test('${labels.length} long labels', () {
        final layout = layoutBitcoin(count: labels.length, labels: labels);
        expect(layout.obstacles, contains(bitcoinCubeObstacle));
        for (final box in layout.labels) {
          expect(box.isEmpty, isFalse);
          expect(box.overlaps(bitcoinCubeObstacle), isFalse, reason: '$box');
        }
        _expectClean(layout, 'bitcoin long');
      });
    }

    test('a label too long for the column shrinks beside its node', () {
      final layout = layoutBitcoin(
        count: 4,
        labels: const [
          'PRÉPARATION PAYJOIN',
          'ÉCHEC DU PAYJOIN',
          'ENVOYÉ',
          'CONFIRMÉ',
        ],
      );
      for (final (i, box) in layout.labels.indexed) {
        expect(layout.sides[i], PaymentLabelSide.right);
        expect(box.center.dy, closeTo(layout.nodes[i].dy, .001));
      }
      _expectClean(layout, 'bitcoin translated');
    });

    test('the obstacle covers the cube over its whole tilt travel', () {
      // Cube silhouette: ±52 × (cos .6 + sin .6) around the centre, slid by
      // at most the travel to the left.
      final left =
          bitcoinCubeCenterX -
          bitcoinCubeTravel -
          52 * (math.cos(.6) + math.sin(.6));
      expect(bitcoinCubeObstacle.left, lessThanOrEqualTo(left));
    });
  });

  test('every column scene keeps long labels off its obstacles', () {
    const long = ['PAYMENT DETECTED', 'BROADCASTED', 'CONFIRMED', 'COMPLETED'];
    for (final n in [2, 3, 4]) {
      final labels = long.take(n).toList();
      _expectClean(layoutLiquid(count: n, labels: labels), 'liquid long');
      _expectClean(layoutArk(count: n, labels: labels), 'ark long');
      _expectClean(layoutArkExit(count: n, labels: labels), 'exit long');
      for (final incoming in [false, true]) {
        _expectClean(
          layoutLightning(count: n, incoming: incoming, labels: labels),
          'lightning long',
        );
        _expectClean(
          layoutSwap(count: n, incoming: incoming, labels: labels),
          'swap long',
        );
      }
    }
  });

  test('the Lightning circuit stays inside the frame', () {
    for (final incoming in [false, true]) {
      for (final o in lightningTrace(incoming: incoming)) {
        expect(paymentFrame.inflate(0).contains(o), isTrue, reason: '$o');
      }
    }
  });

  group('terminal badge', () {
    for (final n in [2, 3, 4]) {
      test('keeps clear of every node, label and stroke ($n)', () {
        final layouts = {
          'bitcoin': layoutBitcoin(count: n, labels: _long.take(n).toList()),
          'liquid': layoutLiquid(count: n, labels: _long.take(n).toList()),
          'ark': layoutArk(count: n, labels: _long.take(n).toList()),
          'exit': layoutArkExit(count: n, labels: _long.take(n).toList()),
        };
        for (final entry in layouts.entries) {
          final spot = placePaymentBadge(entry.value.ink);
          final box = Rect.fromCenter(
            center: spot.center,
            width: spot.size,
            height: spot.size,
          );
          expect(
            paymentFrame.contains(box.topLeft) &&
                paymentFrame.contains(box.bottomRight),
            isTrue,
            reason: '${entry.key} $box',
          );
          for (final label in entry.value.labels) {
            expect(box.overlaps(label), isFalse, reason: '${entry.key} label');
          }
          for (final node in entry.value.nodes) {
            expect(box.contains(node), isFalse, reason: '${entry.key} node');
          }
          for (final stroke in entry.value.strokes) {
            expect(
              _crosses(stroke, box),
              isFalse,
              reason: '${entry.key} stroke',
            );
          }
        }
      });
    }
  });

  group('paymentTextWidth cache', () {
    setUp(clearPaymentTextWidthCache);

    test('measures a label once per text and size', () {
      expect(paymentTextWidthCacheSize, 0);
      final first = paymentTextWidth('Lockup sent', 9);
      expect(paymentTextWidthCacheSize, 1);
      expect(paymentTextWidth('Lockup sent', 9), first);
      expect(paymentTextWidthCacheSize, 1);
      paymentTextWidth('Lockup sent', 8.5);
      paymentTextWidth('Completed', 9);
      expect(paymentTextWidthCacheSize, 3);
    });

    test('stays bounded however many labels are asked for', () {
      for (var i = 0; i < 1000; i++) {
        paymentTextWidth('label $i', 9);
      }
      expect(paymentTextWidthCacheSize, lessThanOrEqualTo(256));
      // An evicted label is measured again to the same width.
      final again = paymentTextWidth('label 0', 9);
      clearPaymentTextWidthCache();
      expect(paymentTextWidth('label 0', 9), again);
    });

    testWidgets('is cleared when the system fonts change', (tester) async {
      paymentTextWidth('Completed', 9);
      expect(paymentTextWidthCacheSize, 1);
      followSystemFontsForPaymentLabels();
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/system',
        SystemChannels.system.codec.encodeMessage(<String, dynamic>{
          'type': 'fontsChange',
        }),
        (_) {},
      );
      expect(paymentTextWidthCacheSize, 0);
    });
  });
}
