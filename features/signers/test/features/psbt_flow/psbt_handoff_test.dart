import 'package:signers/routes.dart';
import 'package:bull_ui/testing.dart';
import 'package:signers/src/psbt_flow/show_psbt/show_psbt_view.dart';
import 'package:signers/signers.dart';
import 'package:get_it/get_it.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final confirm in [true, false]) {
    testWidgets(
      'PSBT ${confirm ? 'Done returns a handoff confirmation' : 'back cancels the handoff'}',
      (tester) async {
        PsbtHandoffResult? result;
        var returned = false;
        final services = GetIt.asNewInstance();
        addTearDown(services.reset);
        final feature = SignersFeature.mount(
          services: services,
          writeNfc: (_, _, _, _) async {},
        );
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (context, state) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    result = await SignersNavigation.showPsbt(
                      context,
                      psbt: 'unsigned',
                    );
                    returned = true;
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
            ...feature.routes,
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(extensions: testBullExtensions),
            localizationsDelegates: const [
              bullUiLocalizationsDelegate,
              SignersLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: SignersLocalizations.supportedLocales,
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        if (confirm) {
          final context = tester.element(find.byType(ShowPsbtView));
          await tester.tap(
            find.text(
              SignersLocalizations.of(context).psbtFlowDone.toUpperCase(),
            ),
          );
        } else {
          router.pop();
        }
        await tester.pumpAndSettle();
        expect(returned, isTrue);
        expect(
          result,
          confirm ? PsbtHandoffResult.readyToReadSignedTransaction : null,
        );
        expect(find.text('Open'), findsOneWidget);
      },
    );
  }
}
