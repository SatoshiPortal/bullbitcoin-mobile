import 'package:bull_ui/app_theme.dart';
import 'package:settings/settings.dart'
    show SettingsLocalizations, TranslationWarningBottomSheet;
import 'package:settings/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('translation notice opens once and contributes externally', (
    tester,
  ) async {
    final launchCalls = <MethodCall>[];
    ModalRoute<dynamic>? noticeRoute;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(noticeRoute?.isCurrent, isFalse);
      launchCalls.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

    await _pump(tester, AppThemeType.light, TranslationWarningBottomSheet.show);
    final open = find.text('OPEN TRANSLATION WARNING');
    final warning = find.byType(TranslationWarningBottomSheet);
    await tester.tap(open);
    await tester.pumpAndSettle();
    final context = tester.element(warning);
    noticeRoute = ModalRoute.of(context);
    final loc = SettingsLocalizations.of(context);
    final handles = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.constraints?.maxHeight == 4 &&
          ((widget.constraints?.maxWidth ?? 0) >= 35 &&
              (widget.constraints?.maxWidth ?? 0) <= 45),
    );
    expect(handles, findsOneWidget);
    expect(
      find.ancestor(
        of: find.text(loc.translationWarningTitle),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.header == true,
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.widgetWithText(
        BullButton,
        loc.translationWarningContributeButton.toUpperCase(),
      ),
    );
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
    final launch = launchCalls.single;
    expect(launch.method, 'launch');
    expect(
      launch.arguments,
      containsPair(
        'url',
        'https://github.com/SatoshiPortal/bullbitcoin-mobile/tree/develop/localization',
      ),
    );
    expect(launch.arguments, containsPair('useWebView', false));
    expect(launch.arguments, containsPair('useSafariVC', false));

    await _pump(tester, AppThemeType.dark, TranslationWarningBottomSheet.show);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
  });
}

Future<void> _pump(
  WidgetTester tester,
  AppThemeType theme,
  Future<void> Function(BuildContext) open,
) async {
  Device.screen = const Size(390, 844);
  tester.view.physicalSize = Device.screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.themeData(theme),
      localizationsDelegates: settingsTestLocalizationsDelegates,
      supportedLocales: SettingsLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: BullButton.secondary(
              label: 'Open translation warning',
              onPressed: () => open(context),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
