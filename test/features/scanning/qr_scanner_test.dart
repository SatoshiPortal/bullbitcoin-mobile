import 'dart:convert';

import 'package:bull_ui/app_theme.dart';
import 'package:scanning/scanning.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:cbor/cbor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/scanner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rust_bindings/rust_bindings.dart';
import 'package:satoshifier/bbqr.dart';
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
      home: Scaffold(
        body: QrScannerWidget(onScanned: scans.add, scanDelay: Duration.zero),
      ),
    ),
  );
  // The viewfinder animates for as long as it is searching: never settle.
  await tester.pump();
  return scans;
}

void _scan(WidgetTester tester, String text) {
  final reader = tester.widget<BarcodeScanner>(find.byType(BarcodeScanner));
  reader.onDetect?.call(
    BarcodeCapture(
      barcodes: [
        Barcode(
          format: BarcodeFormat.qrCode,
          text: text,
          bytes: Uint8List.fromList(utf8.encode(text)),
          position: const BarcodePosition(
            topLeft: Offset.zero,
            topRight: Offset.zero,
            bottomRight: Offset.zero,
            bottomLeft: Offset.zero,
          ),
        ),
      ],
      imageSize: const Size(720, 1280),
      time: DateTime(2026),
    ),
  );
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

      final readerFinder = find.byType(BarcodeScanner);
      final reader = tester.widget<BarcodeScanner>(readerFinder);
      final labels = ScanningLocalizations.of(tester.element(readerFinder));
      expect(reader.template, isNull);
      expect(find.byType(Image), findsNothing);
      expect(find.byTooltip(labels.qrScanGallery), findsOneWidget);
      expect(reader.controller?.options.tryInvert, isTrue);
      expect(reader.controller?.formats, isNull);
      expect(reader.controller?.resolution, CameraResolution.hd);
      expect(reader.controller?.maxBarcodes, 1);

      final bytes = cbor.encode(CborBytes(utf8.encode('fixture')));
      final fixture = UREncoder(
        UR('bytes', Uint8List.fromList(bytes)),
        100,
      ).nextPart();
      _scan(tester, fixture);
      await tester.pump();
      // The localized feedback is immediate, the result follows the acquisition.
      expect(scans, isEmpty);
      expect(find.text(labels.scanningCompletedMessage), findsOneWidget);
      await _play(tester, const Duration(milliseconds: 400));
      expect(scans, ['fixture']);

      _scan(tester, fixture);
      await _play(tester, const Duration(milliseconds: 400));
      expect(scans, ['fixture', 'fixture']);
    },
  );

  testWidgets('passes reordered BBQR frames to the transaction assembler', (
    tester,
  ) async {
    final scans = await _pump(tester, reducedMotion: true);
    const rawTx =
        '020000000111111111111111111111111111111111111111111111111111111111111111'
        '110000000000fdffffff01a0860100000000001600142222222222222222222222222222'
        '22222222222200000000';
    const split = 80;
    final first = 'B\$HT0200${rawTx.substring(0, split).toUpperCase()}';
    final second = 'B\$HT0201${rawTx.substring(split).toUpperCase()}';

    for (final part in [second, second, first]) {
      _scan(tester, part);
    }
    expect(scans, [second, second, first]);

    await tester.runAsync(() async {
      await BullSdk.init();
      try {
        final reader = Bbqr();
        expect((await reader.scanTransaction(scans[0])).$1, isNull);
        expect((await reader.scanTransaction(scans[1])).$1, isNull);
        final (decoded, _) = await reader.scanTransaction(scans[2]);
        expect(decoded?.data, rawTx);
        expect(decoded?.format, TxFormat.hex);
      } finally {
        BullSdk.dispose();
      }
    });
  });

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

      for (final part in [
        parts[1],
        parts[1],
        parts.first,
        ...parts.skip(2).take(parts.length - 3),
      ]) {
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
