import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/generated/l10n/localization.dart';
import 'package:bb_mobile/generated/novlang/novlang_app_localizations.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bb_mobile/router.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novlang/novlang.dart';
import 'package:post_apocalypse/post_apocalypse.dart';

class _FakeApoc extends ChangeNotifier implements Apocalypse {
  @override
  final ValueNotifier<bool> sendingOff = ValueNotifier(false);
  @override
  final ValueNotifier<bool> receivingOff = ValueNotifier(false);
  @override
  final ValueNotifier<ApocalypseState> state = ValueNotifier(
    const ApocalypseState(applies: true, on: false, lastSeen: 0),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePA implements PostApocalypse {
  @override
  final ValueNotifier<bool> activated = ValueNotifier(false);
  @override
  final ValueNotifier<int?> balanceSat = ValueNotifier(null);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'home transfer quick action opens Swap in PA only when PA is activated and otherwise shows sending-off',
    (t) async {
      await locator.reset();
      final apoc = _FakeApoc();
      final pa = _FakePA();
      locator.registerSingleton<Apocalypse>(apoc);
      locator.registerSingleton<PostApocalypse>(pa);
      addTearDown(() async {
        apoc.sendingOff.dispose();
        apoc.receivingOff.dispose();
        apoc.state.dispose();
        pa.activated.dispose();
        pa.balanceSat.dispose();
        await locator.reset();
      });

      final opens = <String>[];
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: [
            apocalypseLocalizationsDelegate,
            ...bullUiLocalizationsDelegates,
            ...novlangLocalizationsDelegates(NovlangPolicy.apple),
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  TextButton(
                    onPressed: () => openHomeTransferQuickAction(
                      ctx,
                      openSwap: (_) => opens.add('swap'),
                    ),
                    child: const Text('TapSwap'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Normal mode: opens Swap.
      await t.tap(find.text('TapSwap'));
      await t.pumpAndSettle();
      expect(opens, ['swap']);

      // Preparation mode: receivingOff=true, sendingOff=false -> opens Swap.
      apoc.receivingOff.value = true;
      await t.tap(find.text('TapSwap'));
      await t.pumpAndSettle();
      expect(opens, ['swap', 'swap']);

      // Post-Apocalypse mode without PA activated -> shows Sending is off.
      apoc.sendingOff.value = true;
      pa.activated.value = false;
      await t.tap(find.text('TapSwap'));
      await t.pumpAndSettle();
      expect(opens, ['swap', 'swap']);
      expect(find.text('Sending is off'), findsOneWidget);
      Navigator.of(t.element(find.text('Sending is off'))).pop();
      await t.pumpAndSettle();

      // Post-Apocalypse mode WITH PA activated -> opens Swap.
      pa.activated.value = true;
      await t.tap(find.text('TapSwap'));
      await t.pumpAndSettle();
      expect(opens, ['swap', 'swap', 'swap']);
    },
  );
}
