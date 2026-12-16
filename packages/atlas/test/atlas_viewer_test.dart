import 'package:atlas/atlas_app.dart';
import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/viewer/atlas_entry_cards.dart';
import 'package:atlas/viewer/atlas_entry_list.dart';
import 'package:atlas/viewer/atlas_flow_rail.dart';
import 'package:atlas/viewer/atlas_frame_pane.dart';
import 'package:atlas/viewer/atlas_location_match.dart';
import 'package:atlas/viewer/atlas_phone_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Smoke coverage for the dev viewer: it must start without the app bootstrap
/// and render both the placeholder pipeline and the one real frame.
void main() {
  Future<void> pumpViewer(WidgetTester tester, {String? initialEntryId}) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AtlasApp(initialEntryId: initialEntryId));
    await tester.pump();
  }

  group('atlasEntryIdFromUri', () {
    test('extracts the entry id from the query string', () {
      expect(
        atlasEntryIdFromUri(
          Uri.parse(
            'https://example.com/bullbitcoin-mobile/atlas/?entry=receive-bitcoin',
          ),
        ),
        'receive-bitcoin',
      );
    });

    test('decodes a percent-encoded entry id', () {
      expect(
        atlasEntryIdFromUri(
          Uri.parse(
            'https://example.com/bullbitcoin-mobile/atlas/?entry=receive%2Dbitcoin',
          ),
        ),
        'receive-bitcoin',
      );
    });

    test('ignores query parameters inside the fragment', () {
      expect(
        atlasEntryIdFromUri(
          Uri.parse(
            'https://example.com/bullbitcoin-mobile/atlas/#/?entry=home-wallet',
          ),
        ),
        isNull,
      );
    });

    test('returns null on invalid percent-encoding without throwing', () {
      expect(
        atlasEntryIdFromUri(
          Uri.parse('https://example.com/bullbitcoin-mobile/atlas/?entry=%FF'),
        ),
        isNull,
      );
      expect(
        atlasEntryIdFromUri(
          Uri.parse('https://example.com/bullbitcoin-mobile/atlas/?other=%FF'),
        ),
        isNull,
      );
      expect(
        atlasEntryIdFromUri(
          Uri.parse(
            'https://example.com/bullbitcoin-mobile/atlas/?other=%FF&entry=receive-bitcoin',
          ),
        ),
        'receive-bitcoin',
      );
    });

    test('returns null when absent or blank', () {
      expect(
        atlasEntryIdFromUri(
          Uri.parse('https://example.com/bullbitcoin-mobile/atlas/'),
        ),
        isNull,
      );
      expect(
        atlasEntryIdFromUri(
          Uri.parse('https://example.com/bullbitcoin-mobile/atlas/?entry='),
        ),
        isNull,
      );
      expect(
        atlasEntryIdFromUri(
          Uri.parse('https://example.com/bullbitcoin-mobile/atlas/?entry=%20'),
        ),
        isNull,
      );
      expect(atlasEntryIdFromUri(Uri.parse('file:///packages/atlas/')), isNull);
    });
  });

  group('atlasEntryAt', () {
    test('matches a path segment for segment', () {
      expect(atlasEntryAt('/receive/bitcoin')?.id, 'receive-bitcoin');
      expect(atlasEntryAt('/receive/bitcoin/')?.id, 'receive-bitcoin');
    });

    test('fills the parameters an entry declares', () {
      expect(atlasEntryAt('/wallet/atlas-btc')?.id, 'accounts-wallet');
      expect(
        atlasEntryAt('/settings/wallet-details/atlas-btc/addresses')?.id,
        'accounts-addresses',
      );
    });

    test('prefers the literal route over the parameterised one', () {
      expect(
        atlasEntryAt('/transaction/payjoin/tx/abc')?.id,
        'activity-payjoin-tx',
      );
      expect(atlasEntryAt('/transaction/abc')?.id, 'activity-transaction');
    });

    test('reports no entry for a location the manifest does not declare', () {
      expect(atlasEntryAt('/coins/unknown'), isNull);
      expect(atlasEntryAt('/'), isNull);
    });
  });

  testWidgets('lists every flow with its count', (tester) async {
    await pumpViewer(tester);

    expect(find.text('App atlas'), findsOneWidget);
    expect(
      find.text(
        '141 routing-table entries · 15 flows · '
        'generated from packages/atlas/manifest.yaml',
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

    expect(
      Theme.of(tester.element(find.text('App atlas'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.byTooltip('Switch to the light theme'));
    await tester.pump();
    expect(find.byTooltip('Switch to the dark theme'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'viewer chrome and framed PIN controls share the semantics tree',
    (tester) async {
      await pumpViewer(tester);

      for (final label in [
        for (var digit = 0; digit < 10; digit++) '$digit',
        'Delete',
        'Unlock',
        'Show PIN',
      ]) {
        expect(
          find.descendant(
            of: find.byType(AtlasPhoneFrame),
            matching: find.bySemanticsLabel(label),
          ),
          findsOneWidget,
          reason: 'The phone must still expose "$label".',
        );
      }

      expect(find.semantics.byLabel('App atlas'), findsOne);
      expect(
        tester.getSemantics(find.byTooltip('Switch to the light theme')),
        isSemantics(tooltip: 'Switch to the light theme', hasTapAction: true),
      );
      final flow = tester.getSemantics(find.text('Home'));
      expect(flow.label, startsWith('Home'));
      expect(flow, isSemantics(hasTapAction: true));
      final search = find.semantics.byLabel('Filter by id, title or path');
      expect(search, findsOne);
      expect(search.evaluate().single, isSemantics(isTextField: true));

      const title = 'App unlock (PIN)';
      final entry = tester.getSemantics(
        find.descendant(
          of: find.byType(AtlasEntryList),
          matching: find.text(title),
        ),
      );
      expect(entry.label, startsWith(title));
      expect(entry, isSemantics(hasTapAction: true));
      expect(
        tester.getSemantics(
          find.descendant(
            of: find.byType(AtlasFramePane),
            matching: find.text(title),
          ),
        ),
        isSemantics(label: title, hasTapAction: false),
      );
    },
  );

  testWidgets('an entry without a frame shows the placeholder copy', (
    tester,
  ) async {
    await pumpViewer(tester);
    await tester.enterText(find.byType(TextField), 'exchange-secure-upload');
    await tester.pump();
    await tester.tap(find.text('Secure file upload'));
    await tester.pump();

    expect(
      find.text('Preview pending — this entry has no frame yet.'),
      findsOneWidget,
    );
    // The selected entry carries its whole manifest record.
    expect(
      find.descendant(
        of: find.byType(AtlasFramePane),
        matching: find.text('exchange-secure-upload'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'features/bull_exchange/lib/src/settings/exchange_settings_router.dart:181',
      ),
      findsOneWidget,
    );
  });

  testWidgets('an excluded entry shows its note instead of the placeholder', (
    tester,
  ) async {
    // No manifest entry is excluded any more, and a future one may be: the
    // decision lives in the card, so the card is what this test mounts.
    const entry = AtlasEntry(
      id: 'synthetic-excluded',
      flow: 'settings',
      title: 'Synthetic excluded route',
      kind: 'route',
      source: 'synthetic',
      status: 'excluded',
      note: 'Resolves a stored model the atlas cannot hand a frame.',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: Scaffold(body: AtlasExcludedCard(entry: entry)),
      ),
    );
    await tester.pump();

    expect(find.text('Excluded from the atlas'), findsOneWidget);
    expect(
      find.text('Resolves a stored model the atlas cannot hand a frame.'),
      findsWidgets,
    );
    expect(
      find.text('Preview pending — this entry has no frame yet.'),
      findsNothing,
    );
  });

  testWidgets('home-wallet renders the shared wallet home page', (
    tester,
  ) async {
    await pumpViewer(tester);
    await tester.enterText(find.byType(TextField), 'wallet home');
    await tester.pump();
    await tester.tap(find.text('Wallet home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('1,665,000 sats'), findsOneWidget);
    expect(find.text('Bitcoin wallet'), findsOneWidget);
    expect(find.text('Liquid wallet'), findsOneWidget);
    expect(
      find.text('Preview pending — this entry has no frame yet.'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rail and the list follow a link inside the phone', (
    tester,
  ) async {
    await pumpViewer(tester);
    await tester.enterText(find.byType(TextField), 'wallet home');
    await tester.pump();
    await tester.tap(find.text('Wallet home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 match'), findsOneWidget);

    // `Receive` is a wallet-home action; the receive page has its own entry, so
    // the link walks the flow inside the phone.
    await tester.tap(
      find.descendant(
        of: find.byType(AtlasPhoneFrame),
        matching: find.text('Receive'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ReceiveQrPage), findsOneWidget);
    // The viewer around the phone followed: the rail moved to the entry's flow,
    // the list now lists that flow, and the caption names the entry on screen.
    expect(
      tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
      'receive',
    );
    expect(find.text('Receive · 5 entries'), findsOneWidget);
    expect(find.text('/receive/bitcoin'), findsWidgets);
    expect(tester.takeException(), isNull);

    // The page keeps its own back stack, so the phone returns to where it came
    // from and the viewer follows that too.
    await tester.tap(
      find.descendant(
        of: find.byType(AtlasPhoneFrame),
        matching: find.byTooltip('Back'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
      'home',
    );
    expect(find.text('Home · 1 entry'), findsOneWidget);
    expect(find.byType(ReceiveQrPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the viewer follows into a parameterised route', (tester) async {
    await pumpViewer(tester);
    await tester.enterText(find.byType(TextField), 'wallet home');
    await tester.pump();
    await tester.tap(find.text('Wallet home'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // A wallet card opens `/wallet/:walletId` with its own id, so the location
    // the phone lands on is not the pattern the entry declares.
    await tester.tap(
      find.descendant(
        of: find.byType(AtlasPhoneFrame),
        matching: find.text('Bitcoin wallet'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(WalletDetailPage), findsOneWidget);
    expect(
      tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
      'accounts',
    );
    expect(find.text('Accounts · 9 entries'), findsOneWidget);
    expect(find.text('/wallet/:walletId'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a build without real frames says so on every placeholder', (
    tester,
  ) async {
    // What the web tier passes to the placeholder: the frame is missing from
    // this build, not from the atlas.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: AtlasPlaceholderCard(
          entry: atlasEntries.first,
          desktopHint: true,
        ),
      ),
    );

    expect(
      find.text('Preview pending — this entry has no frame yet.'),
      findsOneWidget,
    );
    expect(
      find.text('This frame needs the desktop build — make atlas-run.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('initialEntryId opens the matching flow and entry', (
    tester,
  ) async {
    await pumpViewer(tester, initialEntryId: 'receive-bitcoin');
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
      'receive',
    );
    expect(find.text('Receive · 5 entries'), findsOneWidget);
    expect(find.byType(ReceiveQrPage), findsOneWidget);
    expect(find.textContaining('Unknown entry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an unknown initialEntryId falls back to the default entry with a notice',
    (tester) async {
      await pumpViewer(tester, initialEntryId: 'no-such-entry');

      expect(
        tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
        'start',
      );
      expect(
        find.descendant(
          of: find.byType(AtlasFramePane),
          matching: find.text('App unlock (PIN)'),
        ),
        findsOneWidget,
      );
      expect(
        find.text('Unknown entry "no-such-entry" — showing the default entry.'),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pump();
      expect(find.textContaining('Unknown entry'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'omitting initialEntryId opens the default entry without notice',
    (tester) async {
      await pumpViewer(tester);

      expect(
        tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
        'start',
      );
      expect(
        find.descendant(
          of: find.byType(AtlasFramePane),
          matching: find.text('App unlock (PIN)'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Unknown entry'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selected flow label and indicator use primaryText in dark mode',
    (tester) async {
      await pumpViewer(tester);

      final startText = tester.widget<Text>(
        find.descendant(
          of: find.byType(AtlasFlowRail),
          matching: find.text('Start'),
        ),
      );
      expect(startText.style?.color, AppColors.dark.primaryText);

      final selectedTile = tester.widget<Container>(
        find
            .ancestor(
              of: find.descendant(
                of: find.byType(AtlasFlowRail),
                matching: find.text('Start'),
              ),
              matching: find.byType(Container),
            )
            .first,
      );
      final border = (selectedTile.decoration as BoxDecoration?)?.border;
      expect(
        border,
        isA<Border>().having(
          (b) => b.left.color,
          'left.color',
          AppColors.dark.primaryText,
        ),
      );
    },
  );

  testWidgets(
    'narrow viewport opens ?entry= directly on detail and drills back',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const AtlasApp(initialEntryId: 'receive-bitcoin'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Direct detail view: phone frame visible, flow rail and entry list hidden.
      expect(find.byType(ReceiveQrPage), findsOneWidget);
      expect(find.byType(AtlasFlowRail), findsNothing);
      expect(find.byType(AtlasEntryList), findsNothing);

      // Back button meets the 48x48 minimum touch target with semantic label.
      final backToReceive = find.byTooltip('Back to Receive');
      expect(backToReceive, findsOneWidget);
      final backSize = tester.getSize(backToReceive);
      expect(backSize.width, greaterThanOrEqualTo(48));
      expect(backSize.height, greaterThanOrEqualTo(48));

      // Back to the entry list of the active flow.
      await tester.tap(backToReceive);
      await tester.pump();
      await tester.pump();
      expect(find.byType(AtlasEntryList), findsOneWidget);
      expect(find.text('Receive · 5 entries'), findsOneWidget);
      expect(find.byType(AtlasFramePane), findsNothing);
      final backToFlows = find.byTooltip('Back to flows');
      expect(backToFlows, findsOneWidget);
      final backButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.arrow_back),
          matching: find.byType(IconButton),
        ),
      );
      expect(backButton.focusNode?.hasFocus, isTrue);

      // Picking another entry opens its detail.
      await tester.tap(find.text('Receive liquid'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(AtlasFramePane), findsOneWidget);
      expect(find.byType(AtlasEntryList), findsNothing);

      // Back to entries, then back to flows.
      await tester.tap(find.byTooltip('Back to Receive'));
      await tester.pump();
      expect(find.byType(AtlasEntryList), findsOneWidget);

      await tester.tap(find.byTooltip('Back to flows'));
      await tester.pump();
      expect(find.byType(AtlasFlowRail), findsOneWidget);
      expect(find.byType(AtlasEntryList), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('1440px viewport keeps the three-column layout', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const AtlasApp(initialEntryId: 'receive-bitcoin'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(AtlasFlowRail), findsOneWidget);
    expect(find.byType(AtlasEntryList), findsOneWidget);
    expect(find.byType(AtlasFramePane), findsOneWidget);
    expect(find.byTooltip('Back to Receive'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('layout switches cleanly across the 900px breakpoint', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(899, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const AtlasApp(initialEntryId: 'home-wallet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(AtlasFramePane), findsOneWidget);
    expect(find.byType(AtlasFlowRail), findsNothing);
    expect(find.byType(AtlasEntryList), findsNothing);

    // Navigate inside the phone before resizing.
    await tester.tap(
      find.descendant(
        of: find.byType(AtlasPhoneFrame),
        matching: find.text('Receive'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ReceiveQrPage), findsOneWidget);

    // Narrow -> wide: keeps the navigated page, flow selection and phone stack.
    tester.view.physicalSize = const Size(900, 900);
    await tester.pumpAndSettle();

    expect(find.byType(AtlasFlowRail), findsOneWidget);
    expect(find.byType(AtlasEntryList), findsOneWidget);
    expect(find.byType(AtlasFramePane), findsOneWidget);
    expect(find.byTooltip('Back to Receive'), findsNothing);
    expect(find.byType(ReceiveQrPage), findsOneWidget);
    expect(
      tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
      'receive',
    );

    // Wide -> narrow: still keeps the navigated page and phone back stack.
    tester.view.physicalSize = const Size(899, 900);
    await tester.pumpAndSettle();

    expect(find.byType(AtlasFramePane), findsOneWidget);
    expect(find.byType(AtlasFlowRail), findsNothing);
    expect(find.byType(ReceiveQrPage), findsOneWidget);
    expect(find.byTooltip('Back to Receive'), findsOneWidget);

    // In-phone Back still pops back to Wallet home.
    await tester.tap(
      find.descendant(
        of: find.byType(AtlasPhoneFrame),
        matching: find.byTooltip('Back'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ReceiveQrPage), findsNothing);
    expect(find.text('1,665,000 sats'), findsOneWidget);
    expect(find.byTooltip('Back to Home'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'leaving detail after in-frame navigation keeps the shown entry when widening',
    (tester) async {
      tester.view.physicalSize = const Size(899, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const AtlasApp(initialEntryId: 'home-wallet'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(
        find.descendant(
          of: find.byType(AtlasPhoneFrame),
          matching: find.text('Receive'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ReceiveQrPage), findsOneWidget);

      await tester.tap(find.byTooltip('Back to Receive'));
      await tester.pumpAndSettle();
      expect(find.byType(AtlasEntryList), findsOneWidget);

      tester.view.physicalSize = const Size(900, 900);
      await tester.pumpAndSettle();

      expect(find.byType(ReceiveQrPage), findsOneWidget);
      expect(
        tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail)).selected,
        'receive',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'selecting a flow in wide layout does not steal focus when narrowing',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const AtlasApp());
      await tester.pump();

      await tester.tap(
        find.descendant(
          of: find.byType(AtlasFlowRail),
          matching: find.text('Receive'),
        ),
      );
      await tester.pump();
      await tester.pump();

      tester.view.physicalSize = const Size(899, 900);
      await tester.pump();
      await tester.pump();

      final backButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.arrow_back),
          matching: find.byType(IconButton),
        ),
      );
      expect(backButton.focusNode?.hasFocus, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
