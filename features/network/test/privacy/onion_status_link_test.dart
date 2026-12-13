import 'dart:async';

import 'package:bull_tor/tor.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/setup.dart';
import 'package:network/src/privacy/onion_setup.dart';
import 'package:network/src/privacy/onion_status_link.dart';

final class _Tor extends Mock implements EmbeddedTor {}

final _ready = TorReady(
  TorRoute(
    source: TorSource.embedded,
    endpoint: TorProxyEndpoint(host: '127.0.0.1', port: 9050),
    evidence: TorReadinessEvidence.embeddedBootstrap,
  ),
);
const _offline = TorUnavailable(
  source: TorSource.embedded,
  failure: TorBootstrapTimeoutFailure(),
);
const _address = (
  url: 'p4xtaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaayd.onion:50001',
  enableSsl: false,
);

void main() {
  testWidgets('late edit success must not pop the status sheet', (
    tester,
  ) async {
    final saved = Completer<StagedOnion?>();
    final setup = _failureSetup(stage: (_, _, _) => saved.future);
    addTearDown(setup.close);
    await setup.start(after: Future.value());
    await _mount(tester, setup, (_) async {});
    await tester.tap(find.text('TOR · PROBLEM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EDIT SERVER'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    final route = ModalRoute.of(
      tester.element(find.byType(BullSheetContent).last),
    );
    if (route == null) fail('Missing edit route');
    route.navigator?.pop();
    await tester.pump(const Duration(milliseconds: 16));
    saved.complete(_failingServer());
    await tester.pumpAndSettle();
    expect(find.byType(BullSheetContent), findsOneWidget);
    expect(find.text('Could not verify your servers'), findsOneWidget);
  });

  testWidgets('edit errors are announced and clear on an input change', (
    tester,
  ) async {
    final setup = _failureSetup();
    addTearDown(setup.close);
    await setup.start(after: Future.value());
    await _mount(tester, setup, (_) async {});
    await tester.tap(find.text('TOR · PROBLEM'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EDIT SERVER'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final error = find.text(
      'Enter a valid .onion server address and try again.',
    );
    expect(error, findsOneWidget);
    final live = find.ancestor(
      of: error,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      ),
    );
    expect(live, findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'changed.onion:50001');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
  });

  testWidgets('an inactive status sheet never presents verification success', (
    tester,
  ) async {
    final setup = _failureSetup();
    addTearDown(setup.close);
    await setup.start(after: Future.value());
    await _mount(tester, setup, (_) async {});
    await tester.tap(find.text('TOR · PROBLEM'));
    await tester.pumpAndSettle();
    expect(await setup.useDefault(OnionService.electrum), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Servers verified'), findsNothing);
    expect(find.text('TOR · PROBLEM'), findsNothing);
  });

  testWidgets('Tor failure sheet opens settings and retries Tor', (
    tester,
  ) async {
    final tor = _Tor();
    when(() => tor.states).thenAnswer((_) => const Stream.empty());
    when(tor.ensureReady).thenAnswer((_) async => _offline);
    when(tor.retry).thenAnswer((_) async => _ready);
    var settingsOpened = 0;
    final setup = OnionSetup(
      tor,
      {
        OnionService.electrum: StagedOnion(
          _address,
          'electrum',
          () async => OnionCheck.verified,
          () async => true,
        ),
      },
      (_, _) async => true,
      (_, _, _) async => null,
    );
    addTearDown(setup.close);
    await setup.start(after: Future.value());
    await _mount(tester, setup, (_) async {
      settingsOpened++;
    });
    await tester.tap(find.text('TOR · PROBLEM'));
    await tester.pumpAndSettle();
    expect(find.text('Your servers have not been checked.'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Tor Settings'));
    expect(settingsOpened, 1);
    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();
    expect(find.text('Servers verified'), findsOneWidget);
    expect(find.text('RETRY'), findsNothing);
  });

  testWidgets(
    'server sheet edits and retries, and default removes its final link',
    (tester) async {
      final tor = _Tor();
      when(() => tor.states).thenAnswer((_) => const Stream.empty());
      when(tor.ensureReady).thenAnswer((_) async => _ready);
      var probes = 0;
      var removed = 0;
      OnionAddress? edited;
      final setup = OnionSetup(
        tor,
        {
          OnionService.electrum: StagedOnion(
            _address,
            'original',
            () async {
              probes++;
              return OnionCheck.wrongNetwork;
            },
            () async {
              removed++;
              return true;
            },
          ),
        },
        (_, _) async => true,
        (service, address, replacing) async {
          expect(service, OnionService.electrum);
          expect(replacing, 'original');
          removed++;
          edited = address;
          return StagedOnion(
            address,
            'replacement',
            () async => OnionCheck.unreachable,
            () async {
              removed++;
              return true;
            },
          );
        },
      );
      addTearDown(setup.close);
      await setup.start(after: Future.value());
      await _mount(
        tester,
        setup,
        (_) async => fail('No Tor settings for server failure'),
      );
      final problem = find.text('TOR · PROBLEM');
      final linkInk = find
          .ancestor(of: problem, matching: find.byType(InkWell))
          .first;
      expect(tester.getSize(linkInk).height, greaterThanOrEqualTo(48));
      await tester.tap(problem);
      await tester.pumpAndSettle();
      expect(find.text('Electrum · Wrong network'), findsOneWidget);
      expect(find.text(_address.url), findsNothing);
      await tester.tap(find.text('RETRY'));
      await tester.pumpAndSettle();
      expect(probes, 2);
      await tester.tap(find.text('EDIT SERVER'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(EditableText),
        'replacement.onion:50002:s',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(edited, (url: 'replacement.onion:50002', enableSsl: true));
      expect(removed, 1);
      expect(find.text('Electrum · Unreachable'), findsOneWidget);
      await tester.tap(find.text('USE BULL BITCOIN DEFAULT'));
      await tester.pumpAndSettle();
      expect(removed, 2);
      expect(problem, findsNothing);
      expect(find.byType(BullSheetContent), findsNothing);
    },
  );
}

StagedOnion _failingServer() => StagedOnion(
  _address,
  'electrum',
  () async => OnionCheck.unreachable,
  () async => true,
);

OnionSetup _failureSetup({StageOnion? stage}) {
  final tor = _Tor();
  when(() => tor.states).thenAnswer((_) => const Stream.empty());
  when(tor.ensureReady).thenAnswer((_) async => _ready);
  return OnionSetup(
    tor,
    {OnionService.electrum: _failingServer()},
    (_, _) async => true,
    stage ?? (_, _, _) async => null,
  );
}

Future<void> _mount(
  WidgetTester tester,
  OnionSetup setup,
  Future<void> Function(BuildContext) settings,
) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: const [
      NetworkLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Scaffold(
      body: OnionStatusLink(setup: setup, showTorSettings: settings),
    ),
  ),
);
