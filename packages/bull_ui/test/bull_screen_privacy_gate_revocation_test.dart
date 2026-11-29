import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_app.dart';

/// Draws a secret only while capture blocking is confirmed, across a change of
/// mind from the OS.
///
/// A screen's `Future<bool>` settles once: an acquisition can succeed and be
/// undone later by a call issued for an older state, whose repair the platform
/// may refuse. The gate therefore also follows the live permission, so a
/// revocation hides a secret that is already on screen, and only a later
/// confirmed permission brings it back.
void main() {
  Widget gate(
    Future<bool> protection,
    Stream<bool> changes, {
    VoidCallback? onRetry,
  }) => wrapWithTheme(
    BullScreenPrivacyGate(
      protection: protection,
      protectionGranted: true,
      protectionChanges: changes,
      unavailableMessage: 'Capture protection unavailable',
      retryLabel: 'Retry',
      onRetry: onRetry ?? () {},
      builder: (context) => const Text('the secret'),
    ),
  );

  testWidgets('hides a secret already on screen when protection is revoked', (
    tester,
  ) async {
    final changes = StreamController<bool>.broadcast();
    addTearDown(changes.close);

    final shown = Completer<bool>();
    await tester.pumpWidget(gate(shown.future, changes.stream));
    shown.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsOneWidget);

    changes.add(false);
    await tester.pumpAndSettle();

    expect(find.text('the secret'), findsNothing);
    expect(find.text('Capture protection unavailable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('draws the secret again only once protection is confirmed', (
    tester,
  ) async {
    final changes = StreamController<bool>.broadcast();
    addTearDown(changes.close);

    await tester.pumpWidget(gate(Future.value(true), changes.stream));
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsOneWidget);

    changes.add(false);
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsNothing);

    changes.add(true);
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsOneWidget);
  });

  testWidgets('a revocation seen while protection is pending keeps the secret '
      'hidden', (tester) async {
    final changes = StreamController<bool>.broadcast();
    addTearDown(changes.close);

    final protection = Completer<bool>();
    await tester.pumpWidget(gate(protection.future, changes.stream));
    changes.add(false);
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsNothing);

    protection.complete(true);
    await tester.pumpAndSettle();
    expect(
      find.text('the secret'),
      findsNothing,
      reason: 'the future confirming an old request is not a live permission',
    );
    expect(find.text('Capture protection unavailable'), findsOneWidget);
  });

  testWidgets('keeps its one-shot behaviour when no live permission is '
      'supplied', (tester) async {
    await tester.pumpWidget(
      wrapWithTheme(
        BullScreenPrivacyGate(
          protection: Future.value(true),
          protectionGranted: true,
          unavailableMessage: 'Capture protection unavailable',
          retryLabel: 'Retry',
          onRetry: () {},
          builder: (context) => const Text('the secret'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('the secret'), findsOneWidget);
  });
}
