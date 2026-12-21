import 'package:address_view/src/widgets/full_screen_scanner_view.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'FullScreenScannerView uses onSurfaceFixed bg, close tooltip, and onPrimaryFixed icon',
    (tester) async {
      const cameraChannel = MethodChannel('plugins.flutter.io/camera');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        cameraChannel,
        (call) async => call.method == 'availableCameras' ? <Object>[] : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(cameraChannel, null),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.dark),
          home: FullScreenScannerView(onScannedPaymentRequest: (_) {}),
        ),
      );
      await tester.pump();

      final scaffold = tester.widget<Scaffold>(
        find.descendant(
          of: find.byType(FullScreenScannerView),
          matching: find.byType(Scaffold),
        ),
      );
      expect(scaffold.backgroundColor, AppColors.dark.onSurfaceFixed);

      final closeButton = find.byTooltip('Close');
      expect(closeButton, findsOneWidget);

      final closeIcon = tester.widget<Icon>(
        find.byIcon(CupertinoIcons.xmark_circle),
      );
      expect(closeIcon.color, AppColors.dark.onPrimaryFixed);
    },
  );
}
