import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

/// The permission a secret screen holds right now, and its updates, as the
/// controller behind `ScreenCaptureProtection` publishes them.
final class _Permission {
  _Permission(this.current);

  bool current;
  final _changes = StreamController<bool>.broadcast();

  Stream<bool> get changes => _changes.stream;

  /// Settles a new permission, as a pass does once its platform call returns.
  /// A broadcast event with no listener is dropped, which is exactly what a
  /// gate that has not been built yet misses.
  void settle(bool permitted) {
    current = permitted;
    _changes.add(permitted);
  }

  Future<void> close() => _changes.close();
}

/// A gate the way a secret screen builds it: the permission as it stands now,
/// and the feed that keeps reporting it.
Widget _gate(
  Future<bool> protection, {
  required bool granted,
  Stream<bool>? changes,
}) => wrapWithTheme(
  BullScreenPrivacyGate(
    protection: protection,
    protectionGranted: granted,
    protectionChanges: changes,
    unavailableMessage: 'Capture protection unavailable',
    retryLabel: 'Retry',
    onRetry: () {},
    builder: (context) => const Text('the secret'),
  ),
);

/// The permission can already be revoked when the gate is first built.
///
/// A screen's acquisition settles its future; a later platform call can then
/// take the protection back. The permission feed is a broadcast stream with no
/// replay, so a gate that subscribes after that revocation settles never hears
/// it, and a gate that only knows "the future said true" draws a secret whose
/// screen is no longer protected. The gate therefore also takes the permission
/// as it stands when it is built, and a live update stays the latest word over
/// it.
void main() {
  testWidgets(
    'a permission revoked before the gate was built keeps the secret hidden',
    (tester) async {
      final permission = _Permission(true);
      addTearDown(permission.close);

      // The screen's own acquisition already returned true, then a refused
      // repair took the permission back — both before this gate is built.
      final protection = Future<bool>.value(true);
      permission.settle(false);
      expect(permission.current, isFalse);

      await tester.pumpWidget(
        _gate(
          protection,
          granted: permission.current,
          changes: permission.changes,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('the secret'),
        findsNothing,
        reason:
            'an unprotected screen must not draw its secret, even on the '
            'first frame after a revocation it was not listening for',
      );
      expect(find.text('Capture protection unavailable'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    },
  );

  testWidgets('only a confirmed pass brings the secret back', (tester) async {
    final permission = _Permission(true);
    addTearDown(permission.close);

    permission.settle(false);
    await tester.pumpWidget(
      _gate(
        Future<bool>.value(true),
        granted: permission.current,
        changes: permission.changes,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsNothing);

    // The retry the message offers: the platform confirms capture blocking
    // again, and the gate draws the secret without waiting for anything else.
    permission.settle(true);
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsOneWidget);
  });

  testWidgets(
    'a rebuild that hands over a revoked permission hides the secret',
    (tester) async {
      final protection = Future<bool>.value(true);

      // No feed here: the widget update is the only thing that can carry the
      // revocation, and it must hide the secret on that rebuild.
      await tester.pumpWidget(_gate(protection, granted: true));
      await tester.pumpAndSettle();
      expect(find.text('the secret'), findsOneWidget);

      await tester.pumpWidget(_gate(protection, granted: false));
      await tester.pumpAndSettle();
      expect(find.text('the secret'), findsNothing);
      expect(find.text('Capture protection unavailable'), findsOneWidget);
    },
  );

  testWidgets('a granted value never overrides a revocation the feed '
      'reported', (tester) async {
    final permission = _Permission(true);
    addTearDown(permission.close);

    await tester.pumpWidget(
      _gate(
        Future<bool>.value(true),
        granted: permission.current,
        changes: permission.changes,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsOneWidget);

    permission.settle(false);
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsNothing);

    // A rebuild that still hands over the granted value it had cannot
    // resurrect the secret.
    await tester.pumpWidget(
      _gate(
        Future<bool>.value(true),
        granted: true,
        changes: permission.changes,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsNothing);
  });

  testWidgets('following a different feed re-reads the permission it passes', (
    tester,
  ) async {
    final revoked = _Permission(false);
    addTearDown(revoked.close);
    final granted = _Permission(true);
    addTearDown(granted.close);

    await tester.pumpWidget(
      _gate(
        Future<bool>.value(true),
        granted: revoked.current,
        changes: revoked.changes,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsNothing);

    // The previous feed says nothing about this one, so the permission this
    // widget hands over is the latest word again.
    await tester.pumpWidget(
      _gate(
        Future<bool>.value(true),
        granted: granted.current,
        changes: granted.changes,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsOneWidget);
  });
}
