import 'dart:math' as math;

import 'package:atlas/atlas_entries.g.dart';
import 'package:atlas/frames/pages/atlas_pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullRefreshIndicator, BullTopBar;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ThemeData refreshFrameTheme() =>
    AppTheme.themeData(AppThemeType.light)
        .copyWith(platform: TargetPlatform.android);

Future<void> mountRefreshFrame(WidgetTester tester, String id) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final frame = atlasPageFrames[id];
  if (frame == null) fail('No Atlas frame for $id');
  await tester.pumpWidget(
    MaterialApp(
      theme: refreshFrameTheme(),
      home: Scaffold(body: frame(atlasEntries.singleWhere((e) => e.id == id))),
    ),
  );
  await tester.pump();
}

Finder refreshChrome() {
  final appBar = find.byType(AppBar);
  return appBar.evaluate().isEmpty ? find.byType(BullTopBar) : appBar;
}

double refreshChromeBottom(WidgetTester tester) {
  final chrome = refreshChrome();
  // A toolbar in the scroller belongs to the hero and isn't fixed chrome.
  return chrome.evaluate().isEmpty ||
          find
              .ancestor(of: chrome, matching: find.byType(BullRefreshIndicator))
              .evaluate()
              .isNotEmpty
      ? tester.view.padding.top / tester.view.devicePixelRatio
      : tester.getBottomLeft(chrome).dy;
}

Future<void> expectFrameRefresh(
  WidgetTester tester, {
  required Finder first,
  Finder? slow,
  Finder? stationary,
  Finder? start,
  Finder? pageProgress,
  bool refreshLine = true,
  bool settle = true,
}) async {
  final indicator = find.byType(BullRefreshIndicator);
  expect(indicator, findsOneWidget);
  const markKey = ValueKey('bull-refresh-mark');
  final mark = find.byKey(markKey);
  final before = tester.getRect(first);
  final slowBefore = slow == null ? null : tester.getRect(slow);
  final stationaryBefore = stationary == null
      ? null
      : tester.getRect(stationary);
  expect(mark, findsNothing);

  // Start within the scrollable, but high enough to avoid leaving the phone
  // viewport before reaching the 80 dp rubber-band arming threshold. A top bar
  // floating over the scrollable takes the touch, so start below it.
  final indicatorTop = tester.getTopLeft(indicator);
  final point = start == null
      ? Offset(
          indicatorTop.dx + 190,
          math.max(indicatorTop.dy, refreshChromeBottom(tester)) + 22,
        )
      : tester.getCenter(start);
  final drag = await tester.startGesture(point);
  for (var i = 1; i <= 7; i++) {
    await drag.moveBy(
      const Offset(0, 44),
      timeStamp: Duration(milliseconds: 40 * i),
    );
    await tester.pump(const Duration(milliseconds: 40));
  }
  final travel = tester.getTopLeft(first).dy - before.top;
  expect(travel, greaterThanOrEqualTo(80));
  if (slow != null && slowBefore != null) {
    expect(
      tester.getTopLeft(slow).dy - slowBefore.top,
      closeTo(travel * .25, .1),
    );
    expect(tester.getBottomLeft(slow).dy, lessThan(tester.getTopLeft(mark).dy));
  }
  if (stationary != null && stationaryBefore != null) {
    final current = tester.getRect(stationary);
    expect(current.top, closeTo(stationaryBefore.top, .001));
    expect(current.bottom, closeTo(stationaryBefore.bottom, .001));
    expect(current.left, stationaryBefore.left);
    expect(current.right, stationaryBefore.right);
  }
  expect(tester.getBottomLeft(mark).dy, lessThan(tester.getTopLeft(first).dy));

  await drag.up(timeStamp: const Duration(milliseconds: 320));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
  final contentLines = pageProgress?.evaluate().toSet();
  final lines = find.byType(LinearProgressIndicator).evaluate().where((
    element,
  ) {
    if (contentLines?.contains(element) ?? false) return false;
    final fade = element.findAncestorWidgetOfExactType<FadeTransition>();
    return fade == null || fade.opacity.value > 0;
  });
  if (refreshLine) {
    expect(lines, hasLength(1));
    final line = find.byElementPredicate((element) => element == lines.single);
    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(tester.getSize(line), Size(width, 1.5));
    expect(
      tester.getTopLeft(line).dy,
      closeTo(refreshChromeBottom(tester), .1),
    );
    expect(
      tester.getBottomLeft(line).dy,
      lessThan(tester.getTopLeft(first).dy),
    );
  } else {
    // Wallet homes keep their transparent top bar free of a refresh line.
    expect(lines, isEmpty);
    expect(find.byKey(const ValueKey('bull-refresh-progress')), findsNothing);
  }

  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // The screen can keep an indeterminate progress ticker running at rest.
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 1050));
    await tester.pump();
  }
  expect(mark, findsNothing);
  expect(tester.getRect(first), before);
  if (slow != null) expect(tester.getRect(slow), slowBefore);
  if (stationary != null) expect(tester.getRect(stationary), stationaryBefore);
}
