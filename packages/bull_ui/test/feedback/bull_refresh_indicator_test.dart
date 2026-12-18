import 'dart:async';
import 'dart:ui' show SemanticsAction, SemanticsRole;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/src/animations/bull_refresh_mark.dart';
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _list = ValueKey('list');
const _row = ValueKey('first row');
const _release = Duration(milliseconds: 225);
const _snap = RefreshIndicatorStatus.snap;
const _refresh = RefreshIndicatorStatus.refresh;
const _drag = RefreshIndicatorStatus.drag;
const _armed = RefreshIndicatorStatus.armed;
const _canceled = RefreshIndicatorStatus.canceled;
const _done = RefreshIndicatorStatus.done;

void main() {
  for (final reducedMotion in [false, true]) {
    testWidgets(
      'first-frame show respects a nonzero initial offset (reduced motion: $reducedMotion)',
      (tester) async {
        final key = GlobalKey<BullRefreshIndicatorState>();
        final controller = ScrollController(initialScrollOffset: 200);
        addTearDown(controller.dispose);
        final work = Completer<void>();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          unawaited(key.currentState?.show());
        });
        await _mount(
          tester,
          onRefresh: () => work.future,
          indicatorKey: key,
          controller: controller,
          reducedMotion: reducedMotion,
          showProgress: true,
        );
        await _pumpSnap(tester);
        await tester.pump(const Duration(milliseconds: 300));
        expect(controller.offset, 200);
        expect(
          controller.position.viewportDimension,
          tester.getSize(find.byType(Scaffold)).height,
        );
        expect(_mark, findsNothing);
        expect(
          tester
              .getSize(find.byKey(const ValueKey('bull-refresh-progress')))
              .height,
          1.5,
        );
        work.complete();
        await tester.pumpAndSettle();
      },
    );
  }

  for (final parallax in [false, true]) {
    testWidgets(
      'show away from the edge only overlays a line (parallax: $parallax)',
      (tester) async {
        const headerKey = ValueKey('header');
        const rowKey = ValueKey('row in view');
        const lineKey = ValueKey('bull-refresh-progress');
        final key = GlobalKey<BullRefreshIndicatorState>();
        final work = Completer<void>();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BullPullableBody(
                indicatorKey: key,
                onRefresh: () => work.future,
                slowPlane: parallax
                    ? const SizedBox(key: headerKey, height: 64)
                    : null,
                pinSlowPlane: parallax,
                slivers: [
                  SliverList.builder(
                    itemCount: 40,
                    itemBuilder: (_, i) => SizedBox(
                      key: i == 5 ? rowKey : null,
                      height: 56,
                      child: Text('Row $i'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position;
        position.jumpTo(200);
        await tester.pumpAndSettle();
        final row = find.byKey(rowKey);
        final header = find.byKey(headerKey);
        final rowAtRest = tester.getRect(row);
        final headerAtRest = parallax ? tester.getRect(header) : null;
        final viewportAtRest = position.viewportDimension;
        final extentAtRest = position.maxScrollExtent;
        final state = tester.state<BullRefreshIndicatorState>(find.byKey(key));
        final shown = state.show();
        await _pumpSnap(tester);
        await tester.pump(const Duration(milliseconds: 350));

        void expectNoDisplacement() {
          expect(tester.getRect(row), rowAtRest);
          if (parallax) expect(tester.getRect(header), headerAtRest);
          expect(position.pixels, 200);
          expect(position.viewportDimension, viewportAtRest);
          expect(position.maxScrollExtent, extentAtRest);
          expect(_mark, findsNothing);
        }

        expectNoDisplacement();
        final line = find.byKey(lineKey);
        expect(tester.getSize(line).height, 1.5);
        expect(tester.getTopLeft(line).dy, 0);
        work.complete();
        await shown;
        await tester.pump(const Duration(milliseconds: 1000));
        await tester.pump(const Duration(milliseconds: 200));
        expectNoDisplacement();
        await tester.pumpAndSettle();
        expectNoDisplacement();
      },
    );
  }

  for (final physics in <ScrollPhysics>[
    const ClampingScrollPhysics(),
    const BouncingScrollPhysics(),
  ]) {
    testWidgets('$physics: reversing inside a long list does not arm', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final statuses = <RefreshIndicatorStatus?>[];
      var calls = 0;
      await _mount(
        tester,
        controller: controller,
        physics: physics,
        onStatusChange: statuses.add,
        onRefresh: () async => calls++,
      );
      final touch = await tester.startGesture(const Offset(200, 380));
      await touch.moveBy(const Offset(0, -30));
      await touch.moveBy(const Offset(0, -250));
      await tester.pump();
      await touch.moveBy(const Offset(0, 200));
      await tester.pump();
      expect(controller.offset, greaterThan(0));
      expect(statuses, [_drag]);
      expect(_mark, findsNothing);
      await touch.up();
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(statuses, [_drag, _canceled, null]);
    });
  }

  testWidgets('a fast callback resolves show before its full visual loop', (
    tester,
  ) async {
    final statuses = <RefreshIndicatorStatus?>[];
    var resolved = false;
    await _mount(tester, onRefresh: () async {}, onStatusChange: statuses.add);
    final state = tester.state<BullRefreshIndicatorState>(
      find.byType(BullRefreshIndicator),
    );
    final shown = state.show();
    unawaited(shown.then<void>((_) => resolved = true));
    await _pumpSnap(tester);
    expect(resolved, isTrue);
    await shown;
    expect(statuses, [_snap, _refresh]);

    await tester.pump(const Duration(milliseconds: 949));
    expect(statuses.last, _refresh);
    expect(_mark, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    expect(statuses.last, _done);
    await tester.pumpAndSettle();
    expect(statuses, [_snap, _refresh, _done, null]);
    expect(_mark, findsNothing);
  });

  testWidgets('a slow callback does not add a second visual hold', (
    tester,
  ) async {
    final work = Completer<void>();
    final statuses = <RefreshIndicatorStatus?>[];
    await _mount(
      tester,
      onRefresh: () => work.future,
      onStatusChange: statuses.add,
    );
    final touch = await _pull(tester);
    await touch.up(timeStamp: _release);
    await _pumpSnap(tester);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(statuses.last, _refresh);
    expect(_mark, findsOneWidget);
    work.complete();
    await tester.pump();
    expect(statuses.last, _done);
    await tester.pumpAndSettle();
    expect(statuses, [_drag, _armed, _snap, _refresh, _done, null]);
  });

  for (final physics in <ScrollPhysics>[
    const ClampingScrollPhysics(),
    const BouncingScrollPhysics(),
  ]) {
    testWidgets('$physics: arms and runs once on release', (tester) async {
      final statuses = <RefreshIndicatorStatus?>[];
      final work = Completer<void>();
      final notes = <ScrollNotification>[];
      var refreshes = 0;
      await _mount(
        tester,
        physics: physics,
        onStatusChange: statuses.add,
        onScroll: (note) {
          notes.add(note);
          return false;
        },
        onRefresh: () {
          refreshes++;
          return work.future;
        },
      );

      final start = tester.getTopLeft(find.byKey(_row));
      final touch = await _pull(tester);
      expect(statuses, [_drag, _armed]);
      expect(
        tester.getTopLeft(find.byKey(_row)).dy - start.dy,
        greaterThan(80),
      );
      expect(refreshes, 0);
      if (physics is BouncingScrollPhysics) {
        expect(
          notes.whereType<ScrollUpdateNotification>().any(
            (event) => event.metrics.pixels < 0 && event.dragDetails != null,
          ),
          isTrue,
        );
      } else {
        expect(
          notes.whereType<OverscrollNotification>().any(
            (event) => event.overscroll < 0 && event.dragDetails != null,
          ),
          isTrue,
        );
      }
      await touch.up(timeStamp: _release);
      await _pumpSnap(tester);
      expect(statuses, [_drag, _armed, _snap, _refresh]);
      expect(refreshes, 1);
      final ignored = await _pull(tester);
      await ignored.up(timeStamp: _release);
      expect(statuses, [_drag, _armed, _snap, _refresh]);
      expect(refreshes, 1);

      work.complete();
      await tester.pumpAndSettle();
      expect(statuses, [_drag, _armed, _snap, _refresh, _done, null]);
      expect(tester.binding.transientCallbackCount, 0);
    });
  }

  for (final physics in const [
    ClampingScrollPhysics(),
    BouncingScrollPhysics(),
  ]) {
    testWidgets('$physics: adopts a continuing drag after reaching the edge', (
      tester,
    ) async {
      final controller = ScrollController(initialScrollOffset: 40);
      addTearDown(controller.dispose);
      final statuses = <RefreshIndicatorStatus?>[];
      var calls = 0;
      await _mount(
        tester,
        controller: controller,
        physics: physics,
        onStatusChange: statuses.add,
        onRefresh: () async => calls++,
      );
      final touch = await _pull(tester, distance: 450);
      await touch.up(timeStamp: _release);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(controller.offset, 0);
      expect(statuses, [_drag, _armed, _snap, _refresh, _done, null]);
    });
  }

  testWidgets('only the portion beyond the edge counts toward arming', (
    tester,
  ) async {
    final controller = ScrollController(initialScrollOffset: 410);
    addTearDown(controller.dispose);
    final statuses = <RefreshIndicatorStatus?>[];
    var calls = 0;
    await _mount(
      tester,
      controller: controller,
      onStatusChange: statuses.add,
      onRefresh: () async => calls++,
    );
    final touch = await _pull(tester, distance: 450);
    await touch.up(timeStamp: _release);
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(calls, 0);
    expect(statuses, [_drag, _canceled, null]);
  });

  testWidgets('a new pull can start during the progress fade', (tester) async {
    final statuses = <RefreshIndicatorStatus?>[];
    var calls = 0;
    await _mount(
      tester,
      onRefresh: () async => calls++,
      onStatusChange: statuses.add,
      showProgress: true,
    );
    final state = tester.state<BullRefreshIndicatorState>(
      find.byType(BullRefreshIndicator),
    );
    unawaited(state.show());
    await _pumpSnap(tester);
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump(const Duration(milliseconds: 200));
    expect(statuses.last, _done);
    final pull = await _pull(tester, distance: 450);
    await pull.up(timeStamp: _release);
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  for (final axis in Axis.values) {
    testWidgets('ignores nested $axis scroll notifications', (tester) async {
      final statuses = <RefreshIndicatorStatus?>[];
      final notes = <ScrollNotification>[];
      await _mount(
        tester,
        onStatusChange: statuses.add,
        onScroll: (note) {
          notes.add(note);
          return false;
        },
        onRefresh: () async => fail('Nested scrolling is not refresh'),
        child: ListView(
          key: _list,
          children: [
            SizedBox(
              height: 420,
              child: ListView.builder(
                scrollDirection: axis,
                itemExtent: 80,
                itemCount: 20,
                itemBuilder: (_, i) => Text('Nested $i'),
              ),
            ),
          ],
        ),
      );
      await tester.drag(
        find.text('Nested 0'),
        axis == Axis.vertical ? const Offset(0, 330) : const Offset(330, 0),
      );
      await tester.pumpAndSettle();
      expect(notes.any((n) => n.depth == 1 && n.metrics.axis == axis), isTrue);
      expect(statuses, isEmpty);
    });
  }

  testWidgets('ignores horizontal scrolling at depth zero', (tester) async {
    final statuses = <RefreshIndicatorStatus?>[];
    final notes = <ScrollNotification>[];
    await _mount(
      tester,
      onStatusChange: statuses.add,
      onScroll: (note) {
        notes.add(note);
        return false;
      },
      onRefresh: () async => fail('Horizontal scrolling is not refresh'),
      child: ListView.builder(
        key: _list,
        scrollDirection: Axis.horizontal,
        itemExtent: 80,
        itemCount: 20,
        itemBuilder: (_, i) => Text('Column $i'),
      ),
    );
    await tester.drag(find.byKey(_list), const Offset(340, 0));
    await tester.pumpAndSettle();
    expect(
      notes.whereType<OverscrollNotification>().any(
        (note) => note.depth == 0 && note.metrics.axis == Axis.horizontal,
      ),
      isTrue,
    );
    expect(statuses, isEmpty);
  });

  testWidgets('keeps arm through reversal until below the disarm threshold', (
    tester,
  ) async {
    final statuses = <RefreshIndicatorStatus?>[];
    await _mount(
      tester,
      onStatusChange: statuses.add,
      onRefresh: () async => fail('Disarmed pull refreshed'),
    );
    final touch = await tester.startGesture(const Offset(200, 140));
    // At 600 dp viewport height, these offsets (after drag slop) produce
    // approximately 90, 70, then 53 dp of rubber-band displacement.
    await touch.moveBy(const Offset(0, 18));
    await touch.moveBy(const Offset(0, 193));
    expect(statuses, [_drag, _armed]);
    await touch.moveBy(const Offset(0, -48));
    expect(statuses, [_drag, _armed]);
    await touch.moveBy(const Offset(0, -40));
    expect(statuses, [_drag, _armed, _drag]);
    await touch.up();
    await tester.pumpAndSettle();
    expect(statuses, [_drag, _armed, _drag, _canceled, null]);
  });

  testWidgets(
    'ending an unarmed short-content drag cancels and suppresses glow',
    (tester) async {
      final statuses = <RefreshIndicatorStatus?>[];
      final indicators = <OverscrollIndicatorNotification>[];
      await _mount(
        tester,
        shortContent: true,
        onStatusChange: statuses.add,
        onRefresh: () async => fail('Unarmed pull refreshed'),
        onOverscrollIndicator: (notification) {
          indicators.add(notification);
          return false;
        },
      );
      final touch = await _pull(tester, distance: 95);
      expect(statuses, [_drag]);
      expect(indicators, isEmpty);
      // From the real viewport, the leading decoration is vetoed while dragging
      // but the opposite edge still bubbles.
      final source = tester.element(find.byType(Scrollable));
      final leading = OverscrollIndicatorNotification(leading: true);
      leading.dispatch(source);
      expect(leading.accepted, isFalse);
      final trailing = OverscrollIndicatorNotification(leading: false);
      trailing.dispatch(source);
      expect(trailing.accepted, isTrue);
      expect(indicators, [trailing]);
      await touch.up(timeStamp: _release);
      await tester.pumpAndSettle();
      expect(statuses, [_drag, _canceled, null]);
    },
  );

  testWidgets('mouse drag works on short content, but the wheel does not', (
    tester,
  ) async {
    final statuses = <RefreshIndicatorStatus?>[];
    var calls = 0;
    await _mount(
      tester,
      shortContent: true,
      onStatusChange: statuses.add,
      onRefresh: () async => calls++,
    );
    tester.binding.handlePointerEvent(
      const PointerScrollEvent(
        position: Offset(200, 140),
        scrollDelta: Offset(0, -420),
      ),
    );
    await tester.pumpAndSettle();
    expect(statuses, isEmpty);
    expect(calls, 0);
    final mouse = await _pull(tester, kind: PointerDeviceKind.mouse);
    await mouse.up(timeStamp: _release);
    await tester.pumpAndSettle();
    expect(statuses, [_drag, _armed, _snap, _refresh, _done, null]);
    expect(calls, 1);
  });

  testWidgets('show joins snap and refresh and propagates the callback error', (
    tester,
  ) async {
    final key = GlobalKey<BullRefreshIndicatorState>();
    final statuses = <RefreshIndicatorStatus?>[];
    final work = Completer<void>();
    final error = StateError('Failed to refresh');
    var calls = 0;
    await _mount(
      tester,
      indicatorKey: key,
      onStatusChange: statuses.add,
      onRefresh: () {
        calls++;
        return work.future;
      },
    );
    final state = tester.state<BullRefreshIndicatorState>(find.byKey(key));
    final future = state.show();
    final failure = expectLater(future, throwsA(same(error)));
    expect(state.show(), same(future));
    expect(statuses, [_snap]);
    expect(calls, 0);
    await _pumpSnap(tester);
    expect(state.show(), same(future));
    expect(statuses, [_snap, _refresh]);
    expect(calls, 1);
    work.completeError(error);
    await failure;
    await tester.pumpAndSettle();
    expect(statuses, [_snap, _refresh, _done, null]);
    expect(tester.takeException(), isNull);
  });

  for (final duringRefresh in [false, true]) {
    testWidgets('dispose releases show callers (refreshing: $duringRefresh)', (
      tester,
    ) async {
      final work = Completer<void>();
      var calls = 0;
      await _mount(
        tester,
        onRefresh: () {
          calls++;
          return work.future;
        },
      );
      final state = tester.state<BullRefreshIndicatorState>(
        find.byType(BullRefreshIndicator),
      );
      final future = state.show();
      if (duringRefresh) await _pumpSnap(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await future;
      expect(calls, duringRefresh ? 1 : 0);
      if (duringRefresh) work.completeError(StateError('Late result'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.binding.transientCallbackCount, 0);
    });
  }

  testWidgets(
    'the translated refresh action is separate from the loading announcement',
    (tester) async {
      final work = Completer<void>();
      final statuses = <RefreshIndicatorStatus?>[];
      var calls = 0;
      await _mount(
        tester,
        locale: const Locale('fr'),
        reducedMotion: true,
        onStatusChange: statuses.add,
        onRefresh: () {
          calls++;
          return work.future;
        },
      );
      final localizations = MaterialLocalizations.of(
        tester.element(find.byType(BullRefreshIndicator)),
      );
      final label = localizations.refreshIndicatorSemanticLabel;
      expect(label, isNot('Refresh'));
      final feedback = find.bySemanticsLabel(label);
      final target = find.descendant(
        of: find.byType(BullRefreshIndicator),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.customSemanticsActions?.isNotEmpty ?? false),
        ),
      );
      expect(target, findsOneWidget);
      final node = tester.getSemantics(target);
      final action = CustomSemanticsAction.getIdentifier(
        CustomSemanticsAction(label: label),
      );
      expect(node.getSemanticsData().customSemanticsActionIds, [action]);
      expect(node.getSemanticsData().label, isEmpty);
      expect(feedback, findsNothing);
      node.owner?.performAction(node.id, SemanticsAction.customAction, action);
      await tester.pump();
      expect(calls, 1);
      expect(statuses, [_snap, _refresh]);
      expect(_painter(tester).ink, BullRefreshMark.solid);
      expect(node.getSemanticsData().label, isEmpty);
      expect(node.getSemanticsData().role, isNot(SemanticsRole.loadingSpinner));
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isFalse);
      expect(feedback, findsOneWidget);
      final announcement = tester.getSemantics(feedback).getSemanticsData();
      expect(announcement.role, SemanticsRole.loadingSpinner);
      expect(announcement.flagsCollection.isLiveRegion, isTrue);
      expect(announcement.customSemanticsActionIds, isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      expect(_painter(tester).ink, BullRefreshMark.solid);
      expect(tester.binding.transientCallbackCount, 0);
      work.complete();
      await tester.pumpAndSettle();
      expect(statuses, [_snap, _refresh, _done, null]);
      expect(_mark, findsNothing);
      expect(feedback, findsNothing);
    },
  );

  testWidgets(
    'mark facets loop at the reference times and recompose on completion',
    (tester) async {
      final work = Completer<void>();
      await _mount(tester, onRefresh: () => work.future);
      final state = tester.state<BullRefreshIndicatorState>(
        find.byType(BullRefreshIndicator),
      );
      final finished = state.show();
      await _pumpSnap(tester);
      expect(_painter(tester).ink, (tl: 0.0, tr: 1.0, bl: 1.0, br: 1.0));
      expect(
        _painter(tester).color,
        Theme.of(tester.element(_mark)).colorScheme.onSurface,
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(_painter(tester).ink, (tl: 0.0, tr: 0.0, bl: 1.0, br: 1.0));
      await tester.pump(const Duration(milliseconds: 100));
      final at160 = _painter(tester).ink;
      expect(at160.tl, closeTo(.6, .01));
      expect((at160.tr, at160.bl, at160.br), (0, 0, 0));
      await tester.pump(const Duration(milliseconds: 90));
      expect(_painter(tester).ink, (tl: 1.0, tr: 1.0, bl: 0.0, br: 0.0));
      await tester.pump(const Duration(milliseconds: 150));
      expect(_painter(tester).ink, BullRefreshMark.solid);
      await tester.pump(const Duration(milliseconds: 550));
      expect(_painter(tester).ink.tl, 0);
      work.complete();
      await finished;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_painter(tester).ink.tl, closeTo(.5, .01));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_painter(tester).ink, BullRefreshMark.solid);
      await tester.pumpAndSettle();
      expect(_mark, findsNothing);
    },
  );

  testWidgets('refresh preserves the focused text input', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final work = Completer<void>();
    await _mount(
      tester,
      onRefresh: () => work.future,
      child: ListView(
        key: _list,
        children: [TextField(focusNode: focus, autofocus: true)],
      ),
    );
    await tester.pump();
    expect(focus.hasPrimaryFocus, isTrue);
    final state = tester.state<BullRefreshIndicatorState>(
      find.byType(BullRefreshIndicator),
    );
    final refresh = state.show();
    await _pumpSnap(tester);
    expect(focus.hasPrimaryFocus, isTrue);
    work.complete();
    await refresh;
    await tester.pumpAndSettle();
    expect(focus.hasPrimaryFocus, isTrue);
  });

  testWidgets('plain bouncing moves the header and body down together', (
    tester,
  ) async {
    const header = ValueKey('header');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: Scaffold(
          body: BullPullableBody(
            onRefresh: () async {},
            slivers: const [
              PinnedHeaderSliver(child: SizedBox(key: header, height: 64)),
              SliverToBoxAdapter(child: SizedBox(key: _row, height: 600)),
            ],
          ),
        ),
      ),
    );
    final heading = find.byKey(header);
    final row = find.byKey(_row);
    final base = tester.getRect(heading);
    final baseRow = tester.getRect(row);
    final touch = await _pull(tester);
    final shift = tester.getTopLeft(heading).dy - base.top;
    expect(shift, greaterThan(80));
    expect(tester.getTopLeft(row).dy - baseRow.top, closeTo(shift, .1));
    expect(_mark, findsOneWidget);
    await touch.up(timeStamp: _release);
    await tester.pumpAndSettle();
    expect(tester.getRect(heading), base);
    expect(tester.getRect(row), baseRow);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform: parallax opens a gap without altering pinned header geometry',
      (tester) async {
        final work = Completer<void>();
        const header = ValueKey('header');
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(platform: platform),
            home: Scaffold(
              body: BullPullableBody(
                showProgress: false,
                onRefresh: () => work.future,
                slowPlane: const SizedBox(
                  key: header,
                  height: 64,
                  child: Text('Header'),
                ),
                pinSlowPlane: true,
                slivers: [
                  SliverList.builder(
                    itemCount: 30,
                    itemBuilder: (_, i) => SizedBox(
                      key: i == 0 ? _row : null,
                      height: 58,
                      child: Text('Row $i'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final heading = find.byKey(header);
        final row = find.byKey(_row);
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position;
        final base = tester.getRect(heading);
        final baseRow = tester.getTopLeft(row).dy;
        final scrollExtent = position.maxScrollExtent;
        final viewportExtent = position.viewportDimension;
        final touch = await _pull(tester);
        final shift = tester.getTopLeft(row).dy - baseRow;
        expect(shift, greaterThan(80));
        expect(
          tester.getTopLeft(heading).dy - base.top,
          closeTo(shift * .25, .1),
        );
        expect(
          position.maxScrollExtent -
              scrollExtent +
              position.viewportDimension -
              viewportExtent,
          closeTo(shift, .1),
        );
        expect(tester.getSize(heading).height, base.height);
        final mark = tester.getRect(_mark);
        expect(
          mark.center.dy,
          inExclusiveRange(tester.getBottomLeft(heading).dy, baseRow + shift),
        );

        await touch.up(timeStamp: _release);
        await _pumpSnap(tester);
        await tester.pump(const Duration(milliseconds: 650));
        position.jumpTo(235);
        await tester.pump();
        expect(tester.getRect(heading).top, closeTo(base.top + 15, .1));
        expect(tester.getSize(heading).height, base.height);
        work.complete();
        await tester.pumpAndSettle();
        expect(tester.getRect(heading), base);
        expect(position.maxScrollExtent, scrollExtent);
        expect(position.pixels, 235);
      },
    );
  }
}

Future<void> _mount(
  WidgetTester tester, {
  required RefreshCallback onRefresh,
  ValueChanged<RefreshIndicatorStatus?>? onStatusChange,
  GlobalKey<BullRefreshIndicatorState>? indicatorKey,
  NotificationListenerCallback<ScrollNotification>? onScroll,
  NotificationListenerCallback<OverscrollIndicatorNotification>?
  onOverscrollIndicator,
  ScrollPhysics? physics,
  ScrollController? controller,
  Widget? child,
  Locale locale = const Locale('en'),
  bool reducedMotion = false,
  bool shortContent = false,
  bool showProgress = false,
}) => tester.pumpWidget(
  MaterialApp(
    locale: locale,
    supportedLocales: [locale],
    localizationsDelegates: bullUiLocalizationsDelegates,
    theme: ThemeData(platform: TargetPlatform.android, useMaterial3: false),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
        child: Scaffold(
          body: NotificationListener<OverscrollIndicatorNotification>(
            onNotification: onOverscrollIndicator,
            child: NotificationListener<ScrollNotification>(
              onNotification: onScroll,
              child: BullRefreshIndicator(
                key: indicatorKey,
                showProgress: showProgress,
                onStatusChange: onStatusChange,
                onRefresh: onRefresh,
                child:
                    child ??
                    ListView.builder(
                      key: _list,
                      physics: physics,
                      controller: controller,
                      itemCount: shortContent ? 1 : 24,
                      itemExtent: 56,
                      itemBuilder: (_, i) =>
                          Text('Row $i', key: i == 0 ? _row : null),
                    ),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<TestGesture> _pull(
  WidgetTester tester, {
  double distance = 320,
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final touch = await tester.startGesture(const Offset(200, 140), kind: kind);
  for (var i = 1; i <= 5; i++) {
    await touch.moveBy(
      Offset(0, distance / 5),
      timeStamp: Duration(milliseconds: i * 40),
    );
    await tester.pump(const Duration(milliseconds: 40));
  }
  return touch;
}

Future<void> _pumpSnap(WidgetTester tester) async {
  // Bouncing begins the snap on the first ballistic update.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 96));
}

Finder get _mark => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is BullRefreshMark,
);

BullRefreshMark _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_mark).painter as BullRefreshMark;
