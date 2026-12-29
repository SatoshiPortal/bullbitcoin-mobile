import 'package:announcements/announcements.dart';
import 'package:announcements/setup.dart';
import 'package:announcements/src/domain/announcements_failure.dart';
import 'package:announcements/src/widgets/announcement_card.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullIcons, BullInfoCard, BullSnackBar;
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

final class _Dismissals implements AnnouncementDismissals {
  final Set<String> ids;
  bool failReads = false;
  bool failWrites = false;

  _Dismissals([Set<String>? ids]) : ids = ids ?? {};

  @override
  Future<Result<List<Dismissal>, AnnouncementsFailure>> read() async =>
      failReads
      ? const Err(AnnouncementStorageFailure())
      : Ok([
          for (final id in ids) (id: id, dismissedAt: DateTime.utc(2026, 12)),
        ]);

  @override
  Future<Result<void, AnnouncementsFailure>> dismiss(
    String id,
    DateTime at,
  ) async {
    if (failWrites) return const Err(AnnouncementStorageFailure());
    ids.add(id);
    return const Ok(null);
  }
}

const _short = AnnouncementMessage(
  id: 'short',
  title: 'Maintenance',
  description: 'Tonight.',
);
final _long = AnnouncementMessage(
  id: 'long',
  title: 'New limits',
  description: List.filled(40, 'Read this carefully').join(' '),
);

Future<void> _pump(
  WidgetTester tester,
  _Dismissals dismissals,
  List<AnnouncementMessage> messages, {
  TextDirection direction = TextDirection.ltr,
}) async {
  final feature = AnnouncementsFeature.mount(
    dismissals: dismissals,
    isAppUpdateRequired: () => false,
    watchAppUpdateRequired: () => const Stream.empty(),
    openPayjoinSettings: (_) {},
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        AnnouncementsLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: CustomScrollView(
          key: UniqueKey(),
          slivers: [
            SliverToBoxAdapter(
              child: Directionality(
                textDirection: direction,
                child: feature.messages(messages),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

bool _isCut(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

Finder _dialogButton(String label) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(label));

void main() {
  testWidgets('a long message is cut, expands on tap and collapses again', (
    tester,
  ) async {
    await _pump(tester, _Dismissals(), [_long]);
    final collapsed = tester.getSize(find.byType(AnnouncementCard)).height;
    expect(_isCut(tester, _long.description), isTrue);

    await tester.tap(find.text(_long.title));
    await tester.pumpAndSettle();
    expect(_isCut(tester, _long.description), isFalse);
    expect(
      tester.getSize(find.byType(AnnouncementCard)).height,
      greaterThan(collapsed),
    );

    await tester.tap(find.text(_long.title));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AnnouncementCard)).height, collapsed);
  });

  testWidgets('a message that fits offers no expansion', (tester) async {
    await _pump(tester, _Dismissals(), [_short]);

    final card = tester.widget<BullInfoCard>(find.byType(BullInfoCard));
    expect(card.onTap, isNull);
    expect(card.expanded, isNull);
  });

  testWidgets('a dismissed message stays hidden, a revised one shows', (
    tester,
  ) async {
    final dismissals = _Dismissals();
    await _pump(tester, dismissals, [_short, _long]);
    expect(find.byType(AnnouncementCard), findsNWidgets(2));

    await tester.tap(find.byTooltip('Dismiss').first);
    await tester.pumpAndSettle();
    await tester.tap(_dialogButton('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text(_short.title), findsNothing);
    expect(find.text(_long.title), findsOneWidget);
    expect(dismissals.ids, {'short'});

    const revised = AnnouncementMessage(
      id: 'short-2',
      title: 'Maintenance over',
      description: 'Done.',
    );
    await _pump(tester, dismissals, [_short, revised]);
    expect(find.text(_short.title), findsNothing);
    expect(find.text(revised.title), findsOneWidget);
  });

  testWidgets('Read in the dismiss dialog expands the message', (tester) async {
    final dismissals = _Dismissals();
    await _pump(tester, dismissals, [_long]);

    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    await tester.tap(_dialogButton('Read'));
    await tester.pumpAndSettle();

    expect(_isCut(tester, _long.description), isFalse);
    expect(dismissals.ids, isEmpty);
  });

  testWidgets('messages survive storage failures, which are reported', (
    tester,
  ) async {
    final dismissals = _Dismissals()
      ..failReads = true
      ..failWrites = true;
    await _pump(tester, dismissals, [_short]);
    expect(find.text(_short.title), findsOneWidget);
    expect(find.text('Oops! Something went wrong'), findsOneWidget);

    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    await tester.tap(_dialogButton('Dismiss'));
    await tester.pumpAndSettle();
    expect(find.text(_short.title), findsOneWidget);
  });

  testWidgets('a second failed dismissal is reported again', (tester) async {
    final dismissals = _Dismissals()..failWrites = true;
    await _pump(tester, dismissals, [_short]);
    for (var attempt = 0; attempt < 2; attempt++) {
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      await tester.tap(_dialogButton('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.text('Oops! Something went wrong'), findsOneWidget);
      BullSnackBar.dismiss();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('swiping to another card collapses the expanded one', (
    tester,
  ) async {
    await _pump(tester, _Dismissals(), [_long, _short]);
    final collapsed = tester.getSize(find.byType(AnnouncementCard).first);
    await tester.tap(find.text(_long.title));
    await tester.pumpAndSettle();
    await tester.fling(find.text(_long.title), const Offset(-500, 0), 2000);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSize(find.widgetWithText(AnnouncementCard, _short.title))
          .height,
      collapsed.height,
    );
  });

  testWidgets('a long title is cut and expands too', (tester) async {
    final message = AnnouncementMessage(
      id: 'title',
      title: List.filled(20, 'Maintenance').join(' '),
      description: 'Tonight.',
    );
    await _pump(tester, _Dismissals(), [message]);
    expect(_isCut(tester, message.title), isTrue);
    await tester.tap(find.text(message.title));
    await tester.pumpAndSettle();
    expect(_isCut(tester, message.title), isFalse);
  });

  testWidgets('an untitled message stays clear of the dismiss icon', (
    tester,
  ) async {
    final untitled = AnnouncementMessage(
      id: 'untitled',
      title: '',
      description: _long.description,
    );
    await _pump(tester, _Dismissals(), [untitled]);

    expect(
      tester.getRect(find.text(untitled.description)).right,
      lessThanOrEqualTo(tester.getRect(find.byIcon(BullIcons.close)).left),
    );
  });

  testWidgets('the dismiss button leaves the leading icon in RTL', (
    tester,
  ) async {
    await _pump(tester, _Dismissals(), [_short], direction: TextDirection.rtl);
    expect(
      tester.getCenter(find.byTooltip('Dismiss')).dx,
      lessThan(tester.getCenter(find.text(_short.title)).dx),
    );
  });

  testWidgets('without messages the section takes no height', (tester) async {
    await _pump(tester, _Dismissals({'short'}), [_short]);
    expect(find.byType(AnnouncementCard), findsNothing);
    expect(
      tester.getSize(find.byType(AnimatedSize, skipOffstage: false)).height,
      0,
    );
  });
}
