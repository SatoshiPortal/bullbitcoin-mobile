import 'package:apocalypse/apocalypse.dart';
import 'package:apocalypse/generated/l10n/apocalypse_localizations.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullHeaderBadge, bullUiLocalizationsDelegates;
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
  const sheetTitle = 'Sending is off';
  const sheetBody =
      'A quantum apocalypse was detected, so a payment from your other wallets could be stolen. Only your Post-Apocalypse wallet can send.';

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
    expect(t.getSize(find.byType(CustomPaint).last), const Size.square(14));
    apoc.state.value = const ApocalypseState(applies: true, on: false);
    await t.pump();
    expect(find.text('none'), findsOneWidget);
    expect(find.byType(BullHeaderBadge), findsNothing);
  });
}
