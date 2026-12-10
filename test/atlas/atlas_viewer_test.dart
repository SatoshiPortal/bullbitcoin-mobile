import 'package:bb_mobile/atlas/atlas_app.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Smoke coverage for the dev viewer: it must start without the app bootstrap
/// and render both the placeholder pipeline and the one real frame.
void main() {
  Future<void> pumpViewer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const AtlasApp());
    await tester.pump();
  }

  testWidgets('lists every flow with its count', (tester) async {
    await pumpViewer(tester);

    expect(find.text('App atlas'), findsOneWidget);
    expect(
      find.text(
        '136 routing-table entries · 15 flows · '
        'generated from atlas/manifest.yaml',
      ),
      findsOneWidget,
    );
    for (final flow in const [
      'Start',
      'Home',
      'Receive',
      'Send',
      'Move',
      'Activity',
      'Accounts',
      'Tools',
      'Settings',
      'Backup',
      'Ark',
      'Import',
      'Exchange',
      'Signers',
      'Shell',
    ]) {
      expect(find.text(flow), findsOneWidget, reason: flow);
    }

    await tester.tap(find.byTooltip('Switch to the dark theme'));
    await tester.pump();
    expect(find.byTooltip('Switch to the light theme'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an entry without a frame shows the placeholder copy', (
    tester,
  ) async {
    await pumpViewer(tester);

    expect(
      find.text('Preview pending — this entry has no frame yet.'),
      findsOneWidget,
    );
    // The selected entry carries its whole manifest record.
    expect(find.text('start-app-unlock'), findsOneWidget);
    expect(find.text('features/access/lib/src/routes.dart:31'), findsOneWidget);
  });

  testWidgets('an excluded entry shows its note instead of the placeholder', (
    tester,
  ) async {
    await pumpViewer(tester);
    await tester.enterText(find.byType(TextField), 'exchange-security');
    await tester.pump();
    await tester.tap(find.text('Exchange security'));
    await tester.pump();

    expect(find.text('Excluded from the atlas'), findsOneWidget);
    expect(
      find.text('Preview pending — this entry has no frame yet.'),
      findsNothing,
    );
  });

  testWidgets('home-wallet renders the real OverviewHomeScreen frame', (
    tester,
  ) async {
    await pumpViewer(tester);
    await tester.enterText(find.byType(TextField), 'wallet home');
    await tester.pump();
    await tester.tap(find.text('Wallet home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Total balance'), findsOneWidget);
    expect(find.text('Bitcoin wallet'), findsOneWidget);
    expect(find.text('Liquid wallet'), findsOneWidget);
    expect(
      find.text('Preview pending — this entry has no frame yet.'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
