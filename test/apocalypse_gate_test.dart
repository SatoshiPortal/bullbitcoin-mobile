import 'package:apocalypse/apocalypse.dart';
import 'package:bb_mobile/apocalypse_gate.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MockApocalypse extends Mock implements Apocalypse {}

void main() {
  testWidgets(
    'unlessSendingOff shows sheet and skips action when sendingOff is true, and runs action otherwise',
    (t) async {
      final services = GetIt.asNewInstance();
      addTearDown(services.reset);

      late BuildContext hostContext;
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: testBullExtensions,
            textTheme: testBullTypography.toTextTheme(),
          ),
          localizationsDelegates: const [
            apocalypseLocalizationsDelegate,
            ...bullUiLocalizationsDelegates,
          ],
          supportedLocales: const [Locale('en')],
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      var ran = 0;
      unlessSendingOff(hostContext, () => ran++, services: services);
      expect(ran, 1);
      expect(find.text('Sending is off'), findsNothing);

      final sendingOff = ValueNotifier<bool>(false);
      addTearDown(sendingOff.dispose);
      final apocalypse = _MockApocalypse();
      when(() => apocalypse.sendingOff).thenReturn(sendingOff);
      services.registerSingleton<Apocalypse>(apocalypse);

      unlessSendingOff(hostContext, () => ran++, services: services);
      expect(ran, 2);
      expect(find.text('Sending is off'), findsNothing);

      sendingOff.value = true;
      unlessSendingOff(hostContext, () => ran++, services: services);
      await t.pumpAndSettle();
      expect(ran, 2);
      expect(find.text('Sending is off'), findsOneWidget);

      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('Sending is off'), findsNothing);
    },
  );
}
