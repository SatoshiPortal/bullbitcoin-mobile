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

  /// The focus node the filter field actually uses, whichever way it was built.
  FocusNode filterFocus(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byType(EditableText),
        ),
      )
      .focusNode;

  testWidgets('wide layout leaves room for the phone and selects flows', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpViewer(tester);
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pump();
    expect(
      tester.getSize(find.byType(AtlasFramePane)).width,
      greaterThanOrEqualTo(870),
    );
    final selector = find.bySemanticsLabel(RegExp('Select flow'));
    expect(selector, findsOneWidget);
    await tester.tap(selector);
    await tester.pumpAndSettle();
    final menuItem = find.byType(PopupMenuItem<String>).first;
    expect(tester.getSize(menuItem).width, greaterThanOrEqualTo(284));
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    expect(find.text('Home · 1 entry'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('entry rows have at least 48 pixels of touch height', (
    tester,
  ) async {
    await pumpViewer(tester);
    final title = find.descendant(
      of: find.byType(AtlasEntryList),
      matching: find.text('App unlock (PIN)'),
    );
    final row = find.ancestor(of: title, matching: find.byType(InkWell)).first;
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
  });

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
        '136 routing-table entries · 15 flows · '
        'generated from packages/atlas/manifest.yaml',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Select flow'));
    await tester.pumpAndSettle();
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
    final rail = tester.widget<AtlasFlowRail>(find.byType(AtlasFlowRail));
    for (final item in tester.widgetList<PopupMenuItem<String>>(
      find.byType(PopupMenuItem<String>),
    )) {
      expect(rail.counts[item.value], isNotNull);
      expect(
        find.descendant(
          of: find.byWidget(item),
          matching: find.text('${rail.counts[item.value]}'),
        ),
        findsOneWidget,
      );
    }
    await tester.tap(find.text('Start').last);
    await tester.pumpAndSettle();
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
      final flow = tester.getSemantics(find.byTooltip('Select flow'));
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
    expect(find.text('Accounts · 4 entries'), findsOneWidget);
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

      final startText = tester.widget<Text>(find.text('Start · 6'));
      expect(startText.style?.color, AppColors.dark.primaryText);
      await tester.tap(find.byTooltip('Select flow'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('Start')).style?.color,
        AppColors.dark.primaryText,
      );
    },
  );

  testWidgets('the open flow menu marks the current flow as selected', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpViewer(tester);

    await tester.tap(find.byTooltip('Select flow'));
    await tester.pumpAndSettle();

    // Colour alone does not reach a screen reader: the current flow carries the
    // selected flag, and the others say they are not it.
    expect(
      tester.getSemantics(find.text('Start')),
      isSemantics(isSelected: true),
    );
    expect(
      tester.getSemantics(find.text('Home')),
      isSemantics(isSelected: false),
    );

    semantics.dispose();
  });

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
      expect(find.byTooltip('Select flow'), findsOneWidget);
      expect(find.byTooltip('Back to flows'), findsNothing);
      // Focus must not land in the filter field: on a phone that opens the
      // software keyboard on every return from a detail. The selector holds it.
      expect(filterFocus(tester).hasFocus, isFalse);
      expect(
        tester
            .widget<AtlasFlowRail>(find.byType(AtlasFlowRail))
            .focusNode
            ?.hasFocus,
        isTrue,
      );

      // Picking another entry opens its detail.
      await tester.tap(find.text('Receive liquid'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(AtlasFramePane), findsOneWidget);
      expect(find.byType(AtlasEntryList), findsNothing);

      // Back to entries, then select another flow.
      await tester.tap(find.byTooltip('Back to Receive'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(AtlasEntryList), findsOneWidget);
      await tester.tap(find.byTooltip('Select flow'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(find.byType(AtlasFlowRail), findsOneWidget);
      expect(find.text('Home · 1 entry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the narrow entries pane keeps a heading over its list', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const AtlasApp(initialEntryId: 'receive-bitcoin'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byTooltip('Back to Receive'));
    await tester.pump();
    await tester.pump();

    // The entries pane drops the navigation bar, so its caption is what tells a
    // screen reader which list this is.
    expect(
      tester.getSemantics(find.text('Receive · 5 entries')),
      isSemantics(isHeader: true),
    );

    semantics.dispose();
  });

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
    final receiveInPhone = find.descendant(
      of: find.byType(AtlasPhoneFrame),
      matching: find.text('Receive'),
    );
    await tester.ensureVisible(receiveInPhone);
    await tester.pumpAndSettle();
    await tester.tap(receiveInPhone);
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

      final receiveInPhone = find.descendant(
        of: find.byType(AtlasPhoneFrame),
        matching: find.text('Receive'),
      );
      await tester.ensureVisible(receiveInPhone);
      await tester.pumpAndSettle();
      await tester.tap(receiveInPhone);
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

      await tester.tap(find.byTooltip('Select flow'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Receive').last);
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(899, 900);
      await tester.pump();
      await tester.pump();

      expect(find.text('Receive · 5 entries'), findsOneWidget);
      expect(filterFocus(tester).hasFocus, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow viewport fits phone frame to width, scrolls vertically, and compacts header',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const AtlasApp(initialEntryId: 'receive-bitcoin'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Header is compact: title and theme toggle remain, count subtitle hidden.
      expect(find.text('App atlas'), findsOneWidget);
      expect(find.byTooltip('Switch to the light theme'), findsOneWidget);
      expect(find.textContaining('routing-table'), findsNothing);

      // Phone frame fits available width (scale >= 0.85, never upscaled).
      final frameSize = tester.getSize(find.byType(AtlasPhoneFrame));
      final scale = frameSize.width / AtlasPhoneFrame.size.width;
      expect(scale, greaterThanOrEqualTo(0.85));
      expect(scale, lessThanOrEqualTo(1.0));
      expect(
        frameSize.height,
        moreOrLessEquals(AtlasPhoneFrame.size.height * scale, epsilon: 1.0),
      );

      // Detail pane scrolls vertically so the bottom of the frame can be reached.
      final scrollable = find.ancestor(
        of: find.byType(AtlasPhoneFrame),
        matching: find.byType(SingleChildScrollView),
      );
      expect(scrollable, findsOneWidget);
      final beforeTop = tester.getTopLeft(find.byType(AtlasPhoneFrame)).dy;
      await tester.drag(scrollable, const Offset(0, -200));
      await tester.pumpAndSettle();
      final afterTop = tester.getTopLeft(find.byType(AtlasPhoneFrame)).dy;
      expect(afterTop, lessThan(beforeTop));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'wide viewport keeps the full phone frame visible without scrolling',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const AtlasApp(initialEntryId: 'receive-bitcoin'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Header keeps its subtitle on wide viewports.
      expect(find.textContaining('routing-table'), findsOneWidget);

      // Full phone frame fits within the 900px viewport height.
      final frameRect = tester.getRect(find.byType(AtlasPhoneFrame));
      expect(frameRect.bottom, lessThanOrEqualTo(900));
      expect(
        find.ancestor(
          of: find.byType(AtlasPhoneFrame),
          matching: find.byType(SingleChildScrollView),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'detail header wraps badges below a long title at 420px pane width without truncating it',
    (tester) async {
      const longTitle = 'Lightning invoice payment request';
      const entry = AtlasEntry(
        id: 'receive-bitcoin',
        flow: 'receive',
        title: longTitle,
        kind: 'route',
        path: '/receive/lightning/invoice',
        source: 'synthetic',
        status: 'covered',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          home: const Scaffold(
            body: SizedBox(
              width: 420,
              height: 800,
              child: AtlasFramePane(entry: entry, shown: entry),
            ),
          ),
        ),
      );
      await tester.pump();

      final titleFinder = find.descendant(
        of: find.byType(AtlasFramePane),
        matching: find.text(longTitle),
      );
      expect(titleFinder, findsOneWidget);

      final titleWidget = tester.widget<Text>(titleFinder);
      expect(titleWidget.maxLines, isNull);
      expect(titleWidget.overflow, isNot(TextOverflow.ellipsis));

      // Badges wrap below the title/path instead of squeezing the title.
      final titleRect = tester.getRect(titleFinder);
      final badgeRect = tester.getRect(find.text('real frame'));
      expect(badgeRect.top, greaterThanOrEqualTo(titleRect.bottom));
      expect(tester.takeException(), isNull);
    },
  );
}
