import 'package:bull_ark/ark_ui.dart';
import 'package:bull_ark/src/data/shared_preferences_ark_lightning_wallet_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'ark_information_widget_test.dart' show app;
import 'ark_operations_test.dart' show account;

void main() {
  test('the pick is kept, and is null until one is made', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final wallets = SharedPreferencesArkLightningWalletRepository();
    Future<ArkLightningWallet?> read() async =>
        switch (await SharedPreferencesArkLightningWalletRepository().read(
          account(),
        )) {
          Ok(:final value) => value,
          Err(:final failure) => throw StateError('$failure'),
        };
    expect(await read(), isNull);
    for (final wallet in ArkLightningWallet.values) {
      expect(await wallets.save(account(), wallet), isA<Ok<void, Object?>>());
      expect(await read(), wallet);
    }
  });

  group('Receive → Lightning', () {
    late ArkLightningWallet? picked;
    late List<Object?> opened;
    late List<bool> answers;
    setUp(() {
      picked = null;
      opened = [];
      answers = [];
    });

    Future<void> tapLightning(WidgetTester tester, {bool ark = true}) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => app(
              Center(
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async => answers.add(
                      await ArkNavigation.receiveLightning(
                        context,
                        ark
                            ? ArkLightningChoice(
                                account(),
                                picked,
                                save: (wallet) async => picked = wallet,
                              )
                            : null,
                      ),
                    ),
                    child: const Text('receive lightning'),
                  ),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/ark/receive',
            builder: (_, state) {
              opened.add(state.extra);
              return const SizedBox();
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.tap(find.text('receive lightning'));
      await tester.pumpAndSettle();
    }

    final sheet = find.byType(ArkLightningWalletSheet);

    testWidgets('asks the first time only, then goes to Ark', (tester) async {
      await tapLightning(tester);
      expect(sheet, findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(find.text('Arrives in your Ark wallet.'));
      await tester.pumpAndSettle();
      expect(picked, ArkLightningWallet.ark);
      expect(opened.toSet().single, isA<ArkLightningReceiveEntry>());

      opened.clear();
      await tapLightning(tester);
      expect(sheet, findsNothing);
      expect(opened, isNotEmpty);
      expect(answers, [true, true]);
    });

    testWidgets('asks the first time only, then stays in Liquid', (
      tester,
    ) async {
      await tapLightning(tester);
      await tester.tap(find.text('Liquid'));
      await tester.pumpAndSettle();
      expect(picked, ArkLightningWallet.liquid);
      await tapLightning(tester);
      expect(sheet, findsNothing);
      expect(answers, [false, false]);
      expect(opened, isEmpty);
    });

    testWidgets('a dismissed question goes nowhere and is asked again', (
      tester,
    ) async {
      await tapLightning(tester);
      Navigator.pop(tester.element(sheet));
      await tester.pumpAndSettle();
      expect(answers, [true]);
      expect(picked, isNull);
      expect(opened, isEmpty);
      await tapLightning(tester);
      expect(sheet, findsOneWidget);
    });

    testWidgets('nothing is asked while Ark is off', (tester) async {
      picked = ArkLightningWallet.ark;
      await tapLightning(tester, ark: false);
      expect(sheet, findsNothing);
      expect(answers, [false]);
      expect(opened, isEmpty);
    });
  });
}
