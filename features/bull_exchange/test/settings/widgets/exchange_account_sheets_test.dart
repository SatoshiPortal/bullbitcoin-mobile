import 'package:bull_ui/app_theme.dart';
import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/testing.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _Sheet { deleteAccount, deleted }

class _SheetObserver extends NavigatorObserver {
  int pops = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is ModalBottomSheetRoute<dynamic>) pops++;
  }
}

void main() {
  for (final theme in [AppThemeType.light, AppThemeType.dark]) {
    for (final action in _Sheet.values) {
      testWidgets('${action.name} in ${theme.name}', (tester) async {
        final observer = _SheetObserver();
        var confirmations = 0;
        Future<void> confirm() async {
          expect(observer.pops, 2);
          confirmations++;
        }

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final router = GoRouter(
          observers: [observer],
          routes: [
            GoRoute(
              path: '/',
              builder: (context, _) => Scaffold(
                body: Center(
                  child: BullButton.secondary(
                    label: 'Open account sheet',
                    onPressed: () => switch (action) {
                      _Sheet.deleteAccount =>
                        ExchangeAccountSheets.confirmDeletion(
                          context,
                          onConfirm: confirm,
                        ),
                      _Sheet.deleted =>
                        ExchangeAccountSheets.showDeletionRequested(context),
                    },
                  ),
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.themeData(theme),
            localizationsDelegates: const [
              ...ExchangeLocalizations.localizationsDelegates,
              bullUiLocalizationsDelegate,
            ],
            supportedLocales: ExchangeLocalizations.supportedLocales,
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();
        final open = find.text('OPEN ACCOUNT SHEET');
        await tester.tap(open);
        await tester.pumpAndSettle();
        final sheet = find.byType(BullBottomSheet);
        expect(sheet, findsOneWidget);
        final loc = ExchangeLocalizations.of(tester.element(sheet));

        final cancelLabel = switch (action) {
          _Sheet.deleteAccount => loc.deleteAccountConfirmationCancel,
          _Sheet.deleted => null,
        };
        if (cancelLabel != null) {
          await tester.tap(find.text(cancelLabel.toUpperCase()));
          await tester.pumpAndSettle();
          expect(sheet, findsNothing);
          expect(confirmations, 0);
          await tester.tap(open);
          await tester.pumpAndSettle();
        }
        if (action == _Sheet.deleted) {
          await tester.tapAt(const Offset(10, 10));
          await tester.pumpAndSettle();
          expect(sheet, findsOneWidget);
        }

        final actionLabel = switch (action) {
          _Sheet.deleteAccount => loc.deleteAccountConfirmationDelete,
          _Sheet.deleted => loc.deleteAccountSuccessClose,
        };
        await tester.tap(
          find.widgetWithText(BullButton, actionLabel.toUpperCase()),
        );
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        expect(confirmations, cancelLabel == null ? 0 : 1);
      });
    }
  }
}
