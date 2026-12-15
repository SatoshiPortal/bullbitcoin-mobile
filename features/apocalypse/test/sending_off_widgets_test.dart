import 'package:apocalypse/apocalypse.dart';
import 'package:apocalypse/generated/l10n/apocalypse_localizations.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullHeaderBadge, BullShapes, bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Apoc extends Fake implements Apocalypse {
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState(applies: true, on: false),
  );
}

class _PopRecorder extends NavigatorObserver {
  final List<String> events;

  _PopRecorder(this.events);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    events.add('pop');
  }
}

void main() {
  const noticeBody =
      'Sending is off. A quantum apocalypse was detected, so a payment from this wallet could be stolen.';
  const noticeMigrateBody =
      '$noticeBody Move its coins to your Post-Apocalypse wallet.';
  const receivingNoticeBody =
      'Sending and receiving are off. A quantum apocalypse was detected, so a payment from this wallet could be stolen, and coins it receives couldn\'t be spent safely.';
  const receivingNoticeMigrateBody =
      '$receivingNoticeBody Move its coins to your Post-Apocalypse wallet.';
  const receivingOnlyNoticeBody =
      'Receiving is off. Apocalypse mode is on, so new coins go to your Post-Apocalypse wallet.';
  const receivingOnlyNoticeMigrateBody =
      '$receivingOnlyNoticeBody Move its coins to your Post-Apocalypse wallet.';
  const sheetTitle = 'Sending is off';
  const sheetBody =
      'A quantum apocalypse was detected, so a payment from your other wallets could be stolen. Only your Post-Apocalypse wallet can send.';
  const receivingSheetTitle = 'Receiving is off';
  const receivingSheetBody =
      'Apocalypse mode is on, so your other wallets can\'t receive: their coins could be stolen once quantum computers can break them. Only your Post-Apocalypse wallet can receive.';
  const receivingSheetButton = 'Receive to Post-Apocalypse';

  Widget wrap(Widget child, {List<NavigatorObserver> observers = const []}) =>
      MaterialApp(
        navigatorObservers: observers,
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        localizationsDelegates: const [
          apocalypseLocalizationsDelegate,
          ...bullUiLocalizationsDelegates,
        ],
        supportedLocales: const [Locale('en')],
        home: Scaffold(body: child),
      );

  testWidgets(
    'SendingOffNotice shows sentence and shows Migrate only with onMigrate',
    (t) async {
      await t.pumpWidget(wrap(const SendingOffNotice()));
      await t.pumpAndSettle();

      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.text(noticeBody), findsOneWidget);
      expect(find.text(noticeMigrateBody), findsNothing);
      expect(find.text('Migrate wallet'), findsNothing);

      var migrated = 0;
      await t.pumpWidget(wrap(SendingOffNotice(onMigrate: () => migrated++)));
      await t.pumpAndSettle();

      expect(find.text(noticeMigrateBody), findsOneWidget);
      expect(find.text('Migrate wallet'), findsOneWidget);
      await t.tap(find.text('Migrate wallet'));
      expect(migrated, 1);
    },
  );

  testWidgets('showSendingOffSheet closes on OK and migrates only when given', (
    t,
  ) async {
    final events = <String>[];
    late BuildContext hostContext;
    await t.pumpWidget(
      wrap(
        Builder(
          builder: (context) {
            hostContext = context;
            return const SizedBox.shrink();
          },
        ),
        observers: [_PopRecorder(events)],
      ),
    );

    final first = showSendingOffSheet(hostContext);
    await t.pumpAndSettle();
    expect(find.text(sheetTitle), findsOneWidget);
    expect(find.text(sheetBody), findsOneWidget);
    expect(find.text('Migrate wallet'), findsNothing);
    expect(find.text('OK'), findsOneWidget);

    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    await first;
    expect(find.text(sheetTitle), findsNothing);

    events.clear();
    final second = showSendingOffSheet(
      hostContext,
      onMigrate: () => events.add('migrate'),
    );
    await t.pumpAndSettle();
    expect(find.text('Migrate wallet'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);

    await t.tap(find.text('Migrate wallet'));
    await t.pumpAndSettle();
    await second;
    expect(events, ['pop', 'migrate']);
    expect(find.text(sheetTitle), findsNothing);
  });

  testWidgets(
    'SendingOffNotice with receivingOff shows receiving copy and keeps Migrate',
    (t) async {
      await t.pumpWidget(wrap(const SendingOffNotice(receivingOff: true)));
      await t.pumpAndSettle();

      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.text(receivingNoticeBody), findsOneWidget);
      expect(find.text(noticeBody), findsNothing);
      expect(find.text(receivingNoticeMigrateBody), findsNothing);
      expect(find.text('Migrate wallet'), findsNothing);

      var migrated = 0;
      await t.pumpWidget(
        wrap(SendingOffNotice(receivingOff: true, onMigrate: () => migrated++)),
      );
      await t.pumpAndSettle();

      expect(find.text(receivingNoticeMigrateBody), findsOneWidget);
      expect(find.text('Migrate wallet'), findsOneWidget);
      await t.tap(find.text('Migrate wallet'));
      expect(migrated, 1);
    },
  );

  testWidgets(
    'SendingOffNotice with sendingOff false and receivingOff true shows preparation copy and Migrate',
    (t) async {
      await t.pumpWidget(
        wrap(const SendingOffNotice(sendingOff: false, receivingOff: true)),
      );
      await t.pumpAndSettle();

      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.text(receivingOnlyNoticeBody), findsOneWidget);
      expect(find.text(receivingNoticeBody), findsNothing);
      expect(find.text(noticeBody), findsNothing);
      expect(find.text(receivingOnlyNoticeMigrateBody), findsNothing);
      expect(find.text('Migrate wallet'), findsNothing);

      var migrated = 0;
      await t.pumpWidget(
        wrap(
          SendingOffNotice(
            sendingOff: false,
            receivingOff: true,
            onMigrate: () => migrated++,
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text(receivingOnlyNoticeMigrateBody), findsOneWidget);
      expect(find.text('Migrate wallet'), findsOneWidget);
      await t.tap(find.text('Migrate wallet'));
      expect(migrated, 1);
    },
  );

  testWidgets(
    'showReceivingOffSheet shows copy and runs primary callback only on button tap',
    (t) async {
      final events = <String>[];
      late BuildContext hostContext;
      await t.pumpWidget(
        wrap(
          Builder(
            builder: (context) {
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
          observers: [_PopRecorder(events)],
        ),
      );

      final withoutButton = showReceivingOffSheet(hostContext);
      await t.pumpAndSettle();
      expect(find.text(receivingSheetTitle), findsOneWidget);
      expect(find.text(receivingSheetBody), findsOneWidget);
      expect(find.text(receivingSheetButton), findsNothing);
      expect(find.text('OK'), findsOneWidget);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      await withoutButton;
      expect(events, ['pop']);
      expect(find.text(receivingSheetTitle), findsNothing);

      events.clear();
      final okWithCallback = showReceivingOffSheet(
        hostContext,
        onReceivePostApocalypse: () => events.add('receive'),
      );
      await t.pumpAndSettle();
      expect(find.text(receivingSheetTitle), findsOneWidget);
      expect(find.text(receivingSheetBody), findsOneWidget);
      expect(find.text(receivingSheetButton), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);

      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      await okWithCallback;
      expect(events, ['pop']);
      expect(find.text(receivingSheetTitle), findsNothing);

      events.clear();
      final primaryTap = showReceivingOffSheet(
        hostContext,
        onReceivePostApocalypse: () => events.add('receive'),
      );
      await t.pumpAndSettle();
      await t.tap(find.text(receivingSheetButton));
      await t.pumpAndSettle();
      await primaryTap;
      expect(events, ['pop', 'receive']);
      expect(find.text(receivingSheetTitle), findsNothing);
    },
  );

  testWidgets('ApocalypseHomeBadgeBuilder shows arb badge while active', (
    t,
  ) async {
    final apoc = _Apoc();
    addTearDown(apoc.state.dispose);
    await t.pumpWidget(
      wrap(
        ApocalypseHomeBadgeBuilder(
          apocalypse: apoc,
          builder: (_, b) => b ?? const Text('none'),
        ),
      ),
    );
    expect(find.text('none'), findsOneWidget);
    expect(find.byType(BullHeaderBadge), findsNothing);
    apoc.state.value = const ApocalypseState(applies: true, on: true);
    await t.pump();
    final ctx = t.element(find.byType(BullHeaderBadge));
    expect(
      ApocalypseLocalizations.of(ctx).apocalypseHomeBadge,
      'Quantum Apocalypse',
    );
    expect(find.text('QUANTUM APOCALYPSE'), findsOneWidget);
    final badgeFinder = find.byType(BullHeaderBadge);
    final atomFinder = find.descendant(
      of: badgeFinder,
      matching: find.byType(ApocalypseAtomIcon),
    );
    expect(atomFinder, findsOneWidget);
    expect(t.widget<ApocalypseAtomIcon>(atomFinder).size, 14);
    expect(
      find.descendant(of: atomFinder, matching: find.byType(CustomPaint)),
      paints..circle(color: testBullTheme.onPrimary),
    );
    expect(t.getSize(find.byType(CustomPaint).last), const Size.square(14));
    apoc.state.value = const ApocalypseState(applies: true, on: false);
    await t.pump();
    expect(find.text('none'), findsOneWidget);
    expect(find.byType(BullHeaderBadge), findsNothing);
  });

  void expectNoteLook(
    WidgetTester t, {
    required Finder noteFinder,
    required String title,
    required String body,
  }) {
    final titleFinder = find.descendant(
      of: noteFinder,
      matching: find.text(title),
    );
    final bodyFinder = find.descendant(
      of: noteFinder,
      matching: find.text(body),
    );
    final ts = t.widget<Text>(titleFinder).style;
    final bs = t.widget<Text>(bodyFinder).style;
    final atomFinder = find.descendant(
      of: noteFinder,
      matching: find.byType(ApocalypseAtomIcon),
    );
    final atom = t.widget<ApocalypseAtomIcon>(atomFinder);
    expect(
      (ts?.fontSize, ts?.fontWeight, ts?.color),
      (
        testBullTypography.label.fontSize,
        FontWeight.w700,
        testBullTheme.onSurface,
      ),
    );
    expect(
      (bs?.fontSize, bs?.fontWeight, bs?.color),
      (
        testBullTypography.label.fontSize,
        FontWeight.w400,
        testBullTheme.onSurfaceVariant,
      ),
    );
    expect(
      (atom.size, atom.color, t.getSize(atomFinder)),
      (18.0, testBullTheme.primary, const Size.square(18)),
    );
    expect(t.getTopLeft(atomFinder).dy, t.getTopLeft(titleFinder).dy);
    final box = t.widget<Container>(
      find.descendant(of: noteFinder, matching: find.byType(Container)),
    );
    final dec = box.decoration as BoxDecoration;
    expect(
      box.padding,
      const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
    );
    expect(
      (dec.color, dec.borderRadius, dec.border),
      (
        testBullTheme.surface,
        BorderRadius.circular(BullShapes.standard.card),
        Border.all(color: testBullTheme.outline),
      ),
    );
    final node = t.getSemantics(noteFinder);
    expect((node.childrenCount, node.label), (0, '$title\n$body'));
    expect(
      find.descendant(of: noteFinder, matching: find.bySemanticsLabel(title)),
      findsNothing,
    );
  }

  testWidgets(
    'EccSpendsDisabledNote renders copy, atom, border, and merged semantics',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        await t.pumpWidget(wrap(const EccSpendsDisabledNote()));
        expectNoteLook(
          t,
          noteFinder: find.byType(EccSpendsDisabledNote),
          title: 'ECC spends disabled.',
          body: 'Only post-quantum transactions allowed.',
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'ApocalypseNote renders supplied copy, atom, border, and merged semantics',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        const title = 'Another note title.';
        const body = 'Another note body.';
        await t.pumpWidget(
          wrap(const ApocalypseNote(title: title, body: body)),
        );
        expectNoteLook(
          t,
          noteFinder: find.byType(ApocalypseNote),
          title: title,
          body: body,
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('EccSpendsDisabledNote fits 320 px width at scale 1.0 and 1.3', (
    t,
  ) async {
    for (final scale in [1.0, 1.3]) {
      await t.pumpWidget(
        wrap(
          MediaQuery(
            data: MediaQueryData(
              size: const Size(320, 800),
              textScaler: TextScaler.linear(scale),
            ),
            child: const SizedBox(width: 320, child: EccSpendsDisabledNote()),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(
        t.getRect(find.byType(EccSpendsDisabledNote)).right,
        lessThanOrEqualTo(320),
      );
    }
  });

  testWidgets('ApocalypseAtomIcon defaults color to IconTheme', (t) async {
    await t.pumpWidget(
      wrap(
        IconTheme(
          data: IconThemeData(color: testBullTheme.primary),
          child: const ApocalypseAtomIcon(),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(ApocalypseAtomIcon),
        matching: find.byType(CustomPaint),
      ),
      paints..circle(color: testBullTheme.primary),
    );
  });
}
