import 'dart:ui' show ImageByteFormat;

import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _steps = <BullConnectionStep>[
  (label: 'Tor Network', status: 'Ready', state: .done),
  (label: 'Server', status: 'Connecting', state: .active),
];

const _instructions =
    'Tor could not finish connecting in time. The network may be blocking Tor, '
    'or it may be too slow. Open the network settings and check the configured '
    'proxy before trying a different route. Keep the app open until the '
    'connection has been established.';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    BullConnectionPose pose = .searching,
    BullConnectionRoute route = .direct,
    bool disable = false,
    bool reduce = false,
    bool visible = true,
    double scale = 1.2,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      home: Scaffold(
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disable,
              reduceMotion: reduce,
              textScaler: TextScaler.linear(scale),
            ),
            child: TickerMode(
              enabled: visible,
              child: SingleChildScrollView(
                child: BullRecoverBullConnection(
                  pose: pose,
                  route: route,
                  steps: _steps,
                  status: 'Checking connection for RecoverBull',
                  explanation: _instructions,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'both transports share the connection component and its step labels',
    (tester) async {
      final semantics = tester.ensureSemantics();
      for (final route in [
        BullConnectionRoute.direct,
        BullConnectionRoute.snowflake,
      ]) {
        await mount(tester, route: route);
        expect(find.byType(BullRecoverBullConnection), findsOneWidget);
        expect(find.bySemanticsLabel('Tor Network'), findsOneWidget);
        expect(find.bySemanticsLabel('Server'), findsOneWidget);
        expect(find.bySemanticsLabel('RecoverBull Server'), findsNothing);
        expect(find.textContaining('countdown'), findsNothing);
        expect(find.textContaining('payment'), findsNothing);
        expect(find.textContaining(RegExp(r'BTC|USD|sat\b')), findsNothing);
      }
      semantics.dispose();
    },
  );

  testWidgets('the static direct and Snowflake feeds draw differently', (
    tester,
  ) async {
    Future<List<int>> pixels() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(
          of: find.byType(BullRecoverBullConnection),
          matching: find.byType(RepaintBoundary),
        ),
      );
      final bytes = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          return (await image.toByteData())?.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      });
      if (bytes == null) throw StateError('Connection frame has no pixels');
      return bytes;
    }

    await mount(tester, disable: true, route: .direct);
    final direct = await pixels();
    await tester.pump(const Duration(seconds: 2));
    expect(await pixels(), orderedEquals(direct));
    await mount(tester, disable: true, route: .snowflake);
    final snowflake = await pixels();
    expect(snowflake, isNot(orderedEquals(direct)));
    await tester.pump(const Duration(seconds: 2));
    expect(await pixels(), orderedEquals(snowflake));
  });

  for (final (name, disable, reduce) in [
    ('disable animations', true, false),
    ('reduce motion', false, true),
  ]) {
    testWidgets('$name leaves search and success motionless', (tester) async {
      for (final pose in [
        BullConnectionPose.searching,
        BullConnectionPose.connected,
      ]) {
        await mount(tester, pose: pose, disable: disable, reduce: reduce);
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.binding.transientCallbackCount, 0);
      }
    });
  }

  testWidgets('only a visible live or terminal scene schedules frames', (
    tester,
  ) async {
    await mount(tester);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await mount(tester, visible: false);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await mount(tester, pose: .held);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, 0);
    await mount(tester, pose: .connected);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pump(BullRecoverBullConnection.finaleDuration);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('the completed device outline fits inside the nominal frame', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(336, 696);
    addTearDown(tester.view.reset);
    await mount(tester, pose: .searching, disable: true);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.descendant(
        of: find.byType(BullRecoverBullConnection),
        matching: find.byType(RepaintBoundary),
      ),
    );
    expect(boundary.size, const Size(336, 302));
    final bottomEdge = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        return data?.getUint8((299 * image.width + 224) * 4);
      } finally {
        image.dispose();
      }
    });
    expect(bottomEdge, greaterThan(165));
  });

  testWidgets(
    'normal motion paints the resolved pose before the handoff deadline',
    (tester) async {
      Future<List<int>?> pixels() {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.descendant(
            of: find.byType(BullRecoverBullConnection),
            matching: find.byType(RepaintBoundary),
          ),
        );
        return tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = await image.toByteData();
            if (data == null) {
              throw StateError('Connection frame has no pixels');
            }
            return data.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
      }

      await mount(tester, pose: .connected);
      // The first tick has no elapsed time. Reserve headroom so even a late
      // first tick leaves an actual frame at the resolved pose before handoff.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 2360));
      expect(tester.binding.transientCallbackCount, 0);
      final visiblePose = await pixels();
      expect(visiblePose, isNotNull);
      await mount(tester, pose: .connected, disable: true);
      expect(await pixels(), orderedEquals(visiblePose ?? const <int>[]));
    },
  );

  for (final size in [const Size(390, 844), const Size(320, 568)]) {
    for (final scale in [1.2, 2.0]) {
      testWidgets('complete copy at $size with text scale $scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await mount(tester, pose: .failed, scale: scale);
        final text = find.text(_instructions);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
        final boxes = paragraph.getBoxesForSelection(
          const TextSelection(
            baseOffset: _instructions.length - 2,
            extentOffset: _instructions.length - 1,
          ),
        );
        expect(boxes.single.right, lessThanOrEqualTo(size.width));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
