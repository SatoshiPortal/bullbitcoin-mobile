import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:receive_pages/receive_pages.dart' show ReceiveScaffoldPage;
import 'package:bull_ui_catalogue/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as kit;
import 'package:url_launcher/link.dart';
import 'package:widgetbook/widgetbook.dart' show runWidgetbook;

void main() {
  testWidgets('published welcome links to Atlas under the same site prefix', (
    tester,
  ) async {
    runWidgetbook(
      catalogueConfig(
        pageUri: Uri.parse('https://example.com/project/docs/catalogue/?q=1'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Explore full pages in the Atlas'), findsOneWidget);
    expect(
      tester.widget<Link>(find.byType(Link)).uri,
      Uri.parse('https://example.com/project/docs/atlas/'),
    );
  });

  testWidgets('standalone welcome does not advertise an Atlas link', (
    tester,
  ) async {
    runWidgetbook(
      catalogueConfig(pageUri: Uri.parse('http://localhost:51234/')),
    );
    await tester.pumpAndSettle();

    expect(find.text('UI component catalogue'), findsOneWidget);
    expect(find.text('Explore full pages in the Atlas'), findsNothing);
    expect(find.byType(Link), findsNothing);
  });

  testWidgets('the welcome inherits Material styles inside the dark shell', (
    tester,
  ) async {
    runWidgetbook(catalogueConfig());
    await tester.pump();

    final heading = find.text('UI component catalogue');
    expect(heading, findsOneWidget);
    final context = tester.element(heading);
    expect(context.findAncestorWidgetOfExactType<kit.Material>(), isNotNull);
    expect(
      kit.DefaultTextStyle.of(context).style,
      isNot(kit.DefaultTextStyle.fallback().style),
    );
    final shell = kit.Theme.of(context);
    expect(shell.brightness, kit.Brightness.dark);
    expect(shell.colorScheme.primary, AppColors.dark.primaryText);
    expect(shell.tabBarTheme.indicatorColor, AppColors.dark.primaryText);
    expect(
      shell.colorScheme.secondaryContainer,
      AppColors.dark.surfaceContainerHighest,
    );
    expect(
      shell.colorScheme.primaryContainer,
      AppColors.dark.primary.withValues(alpha: 0.12),
    );
    expect(shell.colorScheme.errorContainer, AppColors.dark.errorContainer);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the published receive link previews the story in Dark', (
    tester,
  ) async {
    runWidgetbook(
      catalogueConfig(initialRoute: '/?path=pages%2Freceive%2Fbitcoin-receive'),
    );
    await tester.pumpAndSettle();

    final preview = find.byType(ReceiveScaffoldPage);
    expect(preview, findsOneWidget);
    expect(
      kit.Theme.of(tester.element(preview)).brightness,
      kit.Brightness.dark,
    );
    expect(
      kit.Theme.of(tester.element(preview)).colorScheme.primary,
      AppColors.dark.primary,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark shell Addons heading resolves primaryText', (tester) async {
    tester.view.physicalSize = const kit.Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    runWidgetbook(
      catalogueConfig(initialRoute: '/?path=Pages%2FReceive%2FBitcoin+receive'),
    );
    await tester.pumpAndSettle();

    final addonsTab = find.text('Addons');
    expect(addonsTab, findsOneWidget);
    await tester.tap(addonsTab);
    await tester.pumpAndSettle();

    final localeHeading = find.text('Locale');
    expect(localeHeading, findsOneWidget);
    expect(
      tester.widget<kit.Text>(localeHeading).style?.color,
      AppColors.dark.primaryText,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('story args from the route update the Button preview', (
    tester,
  ) async {
    runWidgetbook(
      catalogueConfig(
        initialRoute: Uri(
          path: '/',
          queryParameters: {
            'path': 'buttons/bullbutton/primary',
            'preview': '',
            'label': '{value:Preview action}',
            'disabled': '{value:true}',
          },
        ).toString(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PREVIEW ACTION'), findsOneWidget);
    expect(tester.widget<BullButton>(find.byType(BullButton)).disabled, isTrue);
  });

  test('BullButton catalogue registers Secondary ink instead of Legacy', () {
    final component = catalogueConfig().components.singleWhere(
      (component) => component.name == 'BullButton',
    );
    final names = component.stories.map((story) => story.name);
    expect(names, contains('Secondary ink'));
    expect(names, isNot(contains('Legacy')));
  });
}
