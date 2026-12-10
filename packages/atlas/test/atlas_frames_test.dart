import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_frame.dart';
import 'package:atlas/frames/atlas_frames.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_pages/bull_pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Keeps the framed entries attached to real routes of the manifest.
///
/// A frame is keyed by a manifest id, so a renamed id silently loses its frame
/// and an entry without a path cannot host a nested router at all. Both are
/// static mistakes; this test reports them before the viewer is opened.
void main() {
  AtlasEntry entryOf(String id) {
    for (final entry in atlasEntries) {
      if (entry.id == id) return entry;
    }
    fail('$id is not a manifest entry');
  }

  AtlasFrameBuilder frameOf(String id) =>
      atlasPageFrames[id] ??
      (throw StateError('$id has no page frame in this build'));

  Future<void> pumpFrame(WidgetTester tester, Widget frame) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        home: Scaffold(body: frame),
      ),
    );
    await tester.pump();
  }

  test('every page frame is keyed by a manifest route with a path', () {
    expect(
      atlasPageFrames,
      isNotEmpty,
      reason: 'The web tier renders whatever this map holds.',
    );
    for (final id in atlasPageFrames.keys) {
      final entry = entryOf(id);
      expect(entry.kind, 'route', reason: '$id must be a route entry');
      expect(entry.path, isNotNull, reason: '$id has no path to frame');
      expect(
        entry.status,
        isNot('excluded'),
        reason: '$id is excluded: an excluded entry never renders a frame',
      );
    }
  });

  test('the desktop tier keeps every page frame and its own frames', () {
    expect(atlasFrames.keys, containsAll(atlasPageFrames.keys));
    expect(atlasFrames, contains('home-wallet'));
    expect(
      atlasHasDesktopFrames,
      isTrue,
      reason: 'This test runs on the VM, which loads the desktop tier.',
    );
  });

  test('a frame is only reachable through its manifest entry', () {
    for (final id in atlasFrames.keys) {
      expect(
        atlasEntries.map((entry) => entry.id),
        contains(id),
        reason: '$id is framed but no manifest entry declares it',
      );
    }
  });

  // What each page frame must put in the phone, so a frame that renders an
  // empty box still fails.
  final framedPage = <String, Type>{
    'start-app-unlock': PinUnlockView,
    'start-splash': OnboardingSplashView,
    'settings-hub': SettingsHubView,
    'backup-options': BackupOptionsView,
    'send-payment': PaymentReviewView,
  };

  for (final MapEntry(key: id, value: build) in atlasPageFrames.entries) {
    testWidgets('$id renders its page without the app bootstrap', (
      tester,
    ) async {
      await pumpFrame(tester, build(entryOf(id)));

      final page = framedPage[id];
      expect(page, isNotNull, reason: '$id has no page to assert');
      if (page == null) return;
      expect(find.byType(page), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('send-payment frames the review at its manifest path', (
    tester,
  ) async {
    final entry = entryOf('send-payment');
    await pumpFrame(tester, frameOf(entry.id)(entry));

    expect(find.text('Confirm payment'), findsOneWidget);
    expect(find.text('251 240 sats'), findsOneWidget);
    final router = GoRouter.of(tester.element(find.byType(PaymentReviewView)));
    expect(router.routerDelegate.currentConfiguration.uri.path, entry.path);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a navigation the atlas does not frame says so', (tester) async {
    final entry = entryOf('send-payment');
    await pumpFrame(
      tester,
      AtlasNavigableFrame(entry: entry, builder: (_) => const _NavigatesAway()),
    );
    await tester.pumpAndSettle();

    // Every framed page is a route of the nested router, so a location outside
    // that set lands on the explicit fallback rather than GoRouter's default
    // error page.
    expect(find.text('Not framed by the atlas'), findsOneWidget);
    expect(find.text('/coins'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back leaves the unframed page where it came from', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));

    await tester.tap(find.text('Security PIN'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/pin-code');
    expect(find.text('Not framed by the atlas'), findsOneWidget);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings');
    expect(find.byType(SettingsHubView), findsOneWidget);
  });

  testWidgets('the splash links to the wallet home and the recovery options', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('start-splash')(entryOf('start-splash')));

    await tester.tap(find.text('Recover Wallet'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-options');

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/splash');

    await tester.tap(find.text('Create New Wallet'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('a PIN of four digits unlocks into the wallet home', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('start-app-unlock')(entryOf('start-app-unlock')),
    );

    // The pad scrambles on every tap, so each digit is found by its own label.
    for (final digit in ['1', '2', '3', '4']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/wallet');
  });

  testWidgets('the backup options link to their flows and lift their sheet', (
    tester,
  ) async {
    await pumpFrame(
      tester,
      frameOf('backup-options')(entryOf('backup-options')),
    );

    await tester.tap(find.text('Physical backup'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/onboarding/recover-from-physical');

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Encrypted vault'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/recoverbull-flows');
  });

  testWidgets('the settings hub opens the entries its rows name', (
    tester,
  ) async {
    await pumpFrame(tester, frameOf('settings-hub')(entryOf('settings-hub')));

    await tester.tap(find.text('Service Status'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/service-status');

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Search settings'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/search');
    expect(tester.takeException(), isNull);
  });
}

/// The nested router's current location, read from the frame's page.
///
/// The frame is mounted inside the test's own `MaterialApp`, so the outermost
/// `Scaffold` has no router above it: the last mounted one is the page the
/// nested router is showing. `RouteMatchList.uri` only covers declarative
/// navigation, so a pushed page is read from its own match.
String _location(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).last))
        .routerDelegate
        .currentConfiguration
        .last
        .matchedLocation;

/// Sends the nested router to a location the atlas has no frame for.
class _NavigatesAway extends StatefulWidget {
  const _NavigatesAway();

  @override
  State<_NavigatesAway> createState() => _NavigatesAwayState();
}

class _NavigatesAwayState extends State<_NavigatesAway> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.go('/coins'));
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
