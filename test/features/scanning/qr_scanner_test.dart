import 'dart:convert';

import 'package:bull_ui/app_theme.dart';
import 'package:scanning/scanning.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:cbor/cbor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ur/ur.dart';
import 'package:ur/ur_encoder.dart';

Future<List<String>> _pump(
  WidgetTester tester, {
  bool reducedMotion = false,
}) async {
  const cameraChannel = MethodChannel('plugins.flutter.io/camera');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    cameraChannel,
    (call) async => call.method == 'availableCameras' ? [] : null,
  );
  addTearDown(() => messenger.setMockMethodCallHandler(cameraChannel, null));
  final scans = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('fr'),
      theme: AppTheme.themeData(AppThemeType.light),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
        child: child ?? const SizedBox(),
      ),
      home: Scaffold(body: QrScannerWidget(onScanned: scans.add)),
    ),
  );
  // The viewfinder animates for as long as it is searching: never settle.
  await tester.pump();
  return scans;
}

void _scan(WidgetTester tester, String text) {
  final reader = tester.widget<ReaderWidget>(find.byType(ReaderWidget));
  reader.onScan!(Code(text: text, isValid: true));
}

Future<void> _play(WidgetTester tester, Duration total) async {
  var left = total;
  const frame = Duration(milliseconds: 50);
  while (left > Duration.zero) {
    final step = left < frame ? left : frame;
    await tester.pump(step);
    left -= step;
  }
}

List<String> _urParts({required int fragments}) {
  final payload = Uint8List.fromList(
    cbor.encode(CborBytes(utf8.encode('x' * 400))),
  );
  final encoder = UREncoder(UR('bytes', payload), 400 ~/ fragments);
  final parts = <String>[];
  while (!encoder.isComplete) {
    parts.add(encoder.nextPart());
  }
  return parts;
}

void main() {
  testWidgets(
    'localizes UR feedback and accepts the same result after completion',
    (tester) async {
      final scans = await _pump(tester);

      final readerFinder = find.byType(ReaderWidget);
      final reader = tester.widget<ReaderWidget>(readerFinder);
      final labels = ScanningLocalizations.of(tester.element(readerFinder));
      expect(reader.showScannerOverlay, isFalse);
      expect(find.byType(Image), findsNothing);
      expect(reader.cropPercent, 0.5);
      expect(reader.showGallery, isTrue);
      expect(reader.tryInverted, isTrue);

      final bytes = cbor.encode(CborBytes(utf8.encode('fixture')));
      final fixture = UREncoder(
        UR('bytes', Uint8List.fromList(bytes)),
        100,
      ).nextPart();
      final frame = Code(text: fixture, isValid: true);

      reader.onScan!(frame);
      await tester.pump();
      // The localized feedback is immediate, the result follows the acquisition.
      expect(scans, isEmpty);
      expect(find.text(labels.scanningCompletedMessage), findsOneWidget);
      await _play(tester, const Duration(milliseconds: 400));
      expect(scans, ['fixture']);

      reader.onScan!(frame);
      await _play(tester, const Duration(milliseconds: 400));
      expect(scans, ['fixture', 'fixture']);
    },
  );

  group('UR acquisition', () {
    testWidgets('a partial code is not handed over', (tester) async {
      final scans = await _pump(tester);
      final parts = _urParts(fragments: 8);
      expect(parts.length, greaterThan(2));

      _scan(tester, parts.first);
      await _play(tester, const Duration(seconds: 1));
      expect(scans, isEmpty);
    });

    testWidgets('a complete code is handed over only after the delay', (
      tester,
    ) async {
      final scans = await _pump(tester);
      final parts = _urParts(fragments: 4);

      for (final part in parts.take(parts.length - 1)) {
        _scan(tester, part);
        await _play(tester, const Duration(milliseconds: 50));
      }
      expect(scans, isEmpty);

      _scan(tester, parts.last);
      await _play(tester, const Duration(milliseconds: 399));
      expect(scans, isEmpty);
      await _play(tester, const Duration(milliseconds: 1));
      expect(scans, ['x' * 400]);
    });

    testWidgets('an unreadable code is never handed over', (tester) async {
      final scans = await _pump(tester);

      _scan(tester, 'ur:bytes/not-a-valid-part');
      await _play(tester, const Duration(seconds: 1));

      expect(scans, isEmpty);
    });

    testWidgets('is handed over at once with reduced motion', (tester) async {
      final scans = await _pump(tester, reducedMotion: true);

      for (final part in _urParts(fragments: 4)) {
        _scan(tester, part);
      }
      expect(scans, ['x' * 400]);
    });

    testWidgets('does nothing when disposed during the delay', (tester) async {
      final scans = await _pump(tester);

      for (final part in _urParts(fragments: 4)) {
        _scan(tester, part);
      }
      await _play(tester, const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      expect(scans, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
