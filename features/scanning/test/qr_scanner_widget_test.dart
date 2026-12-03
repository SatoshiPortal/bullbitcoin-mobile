import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/flutter_zxing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scanning/scanning.dart';
import 'package:scanning/src/qr_viewfinder.dart';

void main() {
  testWidgets('draws the viewfinder over a camera that decodes the same area', (
    tester,
  ) async {
    const cameraChannel = MethodChannel('plugins.flutter.io/camera');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      cameraChannel,
      (call) async => call.method == 'availableCameras' ? [] : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(cameraChannel, null));
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: ScanningLocalizations.supportedLocales,
        localizationsDelegates: const [
          ScanningLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ThemeData(extensions: testBullExtensions),
        home: Scaffold(body: QrScannerWidget(onScanned: (_) {})),
      ),
    );
    await tester.pumpAndSettle();

    final reader = tester.widget<ReaderWidget>(find.byType(ReaderWidget));
    final viewfinder = tester.widget<QrViewfinder>(find.byType(QrViewfinder));
    expect(reader.showScannerOverlay, isFalse);
    expect(reader.cropPercent, kQrCropPercent);
    expect(viewfinder.cropPercent, reader.cropPercent);

    // The viewfinder takes no touch and exposes nothing to accessibility.
    final ignore = find.descendant(
      of: find.byType(QrViewfinder),
      matching: find.byType(IgnorePointer),
    );
    expect(
      tester.widgetList<IgnorePointer>(ignore).any((w) => w.ignoring),
      isTrue,
    );
    expect(
      find.descendant(
        of: find.byType(QrViewfinder),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);

    // Painter sized like the reader.
    final painters = tester
        .widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(QrViewfinder),
            matching: find.byType(CustomPaint),
          ),
        )
        .map((paint) => paint.painter)
        .whereType<QrViewfinderPainter>();
    expect(painters, hasLength(1));
    final readerSize = tester.getSize(find.byType(ReaderWidget));
    expect(painters.single.geometry.size, readerSize);
    semantics.dispose();
  });
}
