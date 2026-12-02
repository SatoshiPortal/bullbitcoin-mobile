import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onboarding/src/presentation/await_finale.dart';

void main() {
  for (final reduced in [false, true]) {
    test('waits for done and holds reduced motion: $reduced', () {
      fakeAsync((clock) {
        final done = Completer<void>();
        var finished = false;
        awaitFinale(
          done.future,
          cap: const Duration(milliseconds: 1500),
          reduced: reduced,
        ).then((_) => finished = true);
        clock.elapse(const Duration(milliseconds: 200));
        expect(finished, isFalse);
        done.complete();
        clock.flushMicrotasks();
        expect(finished, !reduced);
        if (reduced) {
          clock.elapse(const Duration(milliseconds: 499));
          expect(finished, isFalse);
          clock.elapse(const Duration(milliseconds: 1));
          expect(finished, isTrue);
        }
      });
    });
  }

  test('completes at the deadline without a callback', () {
    fakeAsync((clock) {
      final done = Completer<void>();
      var finished = false;
      awaitFinale(
        done.future,
        cap: const Duration(milliseconds: 1500),
        reduced: false,
      ).then((_) => finished = true);
      clock.elapse(const Duration(milliseconds: 1499));
      expect(finished, isFalse);
      clock.elapse(const Duration(milliseconds: 1));
      expect(finished, isTrue);
    });
  });
}
