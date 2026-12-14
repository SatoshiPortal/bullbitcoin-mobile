import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/pages.dart';
import 'package:bull_ui_catalogue/main.dart';
// Inspect the effective theme of Widgetbook's legacy Material shell.
// ignore: deprecated_member_use
import 'package:flutter/material.dart'
    as flutter
    show Brightness, DefaultTextStyle, Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as kit;

void main() {
  testWidgets('the welcome inherits Material styles inside the dark shell', (
    tester,
  ) async {
    await tester.pumpWidget(const BullUiCatalogue());
    await tester.pump();

    final heading = find.text('UI component catalogue');
    expect(heading, findsOneWidget);
    final context = tester.element(heading);
    expect(context.findAncestorWidgetOfExactType<kit.Material>(), isNotNull);
    expect(
      flutter.DefaultTextStyle.of(context).style,
      isNot(flutter.DefaultTextStyle.fallback().style),
    );
    final shell = flutter.Theme.of(context);
    expect(shell.brightness, flutter.Brightness.dark);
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

  testWidgets('the first use-case preview defaults to Dark', (tester) async {
    await tester.pumpWidget(
      const BullUiCatalogue(
        initialRoute: '/?path=pages%2Freceive%2Fbitcoin-receive',
      ),
    );
    await tester.pumpAndSettle();

    final preview = find.byType(ReceiveScaffoldPage);
    expect(preview, findsOneWidget);
    expect(
      kit.Theme.of(tester.element(preview)).brightness,
      kit.Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });
}
