import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeApocalypse implements Apocalypse {
  final ValueNotifier<ApocalypseState> _state;
  final ValueNotifier<bool> _sendingOff;
  final ValueNotifier<bool> _receivingOff;
  final ValueNotifier<bool> _dismissed = ValueNotifier(false);

  _FakeApocalypse(ApocalypseState initial)
    : _state = ValueNotifier(initial),
      _sendingOff = ValueNotifier(initial.active),
      _receivingOff = ValueNotifier(
        initial.applies && (initial.on || initial.preparing),
      ) {
    _state.addListener(() {
      final s = _state.value;
      _sendingOff.value = s.active;
      _receivingOff.value = s.applies && (s.on || s.preparing);
    });
  }

  @override
  ValueListenable<ApocalypseState> get state => _state;

  @override
  ValueListenable<bool> get sendingOff => _sendingOff;

  @override
  ValueListenable<bool> get receivingOff => _receivingOff;

  @override
  ValueListenable<bool> get warningDismissed => _dismissed;

  @override
  void dismissWarning() => _dismissed.value = true;

  @override
  Future<bool> sendingOffNow() async => _state.value.active;

  @override
  Future<ApocalypseState> opened() => refresh();

  @override
  Future<ApocalypseServerStatus> checkServerStatus() async =>
      ApocalypseServerStatus.notApplicable;

  @override
  Future<ApocalypseState> refresh() async => _state.value;

  @override
  Future<void> turnOff() async => _state.value = ApocalypseState(
    applies: _state.value.applies,
    on: false,
    preparing: false,
    lastSeen: _state.value.lastSeen,
  );

  @override
  Future<void> turnOn() async => _state.value = ApocalypseState(
    applies: _state.value.applies,
    on: _state.value.on,
    preparing: true,
    lastSeen: _state.value.lastSeen,
  );
}

void main() {
  Future<void> pumpSwitch(WidgetTester t, _FakeApocalypse a) => t.pumpWidget(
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
      home: Scaffold(body: ApocalypseModeSwitch(apocalypse: a)),
    ),
  );

  const offSubtitle =
      'Turn on to get ready: your other wallets stop receiving. It also turns on by itself if an apocalypse is detected.';
  const preparingSubtitle =
      "Getting ready: your other wallets can't receive. Payments still use ECC.";
  const onSubtitle =
      "Payments use post-quantum signatures; other wallets can't send.";

  testWidgets(
    'hidden when not applicable, shown when applicable, and toggles preparation without sheet',
    (t) async {
      final a = _FakeApocalypse(
        const ApocalypseState(applies: false, on: true, lastSeen: 1),
      );
      await pumpSwitch(t, a);
      expect(find.text('Apocalypse mode'), findsNothing);

      a._state.value = const ApocalypseState(
        applies: true,
        on: false,
        lastSeen: null,
      );
      await t.pump();
      expect(find.text('Apocalypse mode'), findsOneWidget);
      expect(find.text(offSubtitle), findsOneWidget);
      expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);

      a._state.value = const ApocalypseState(
        applies: true,
        on: false,
        lastSeen: 0,
      );
      await t.pump();
      expect(find.text('Apocalypse mode'), findsOneWidget);
      expect(find.text(offSubtitle), findsOneWidget);

      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(a.state.value.preparing, isTrue);
      expect(a.state.value.on, isFalse);
      expect(find.text('Turn off apocalypse mode?'), findsNothing);
      expect(find.text(preparingSubtitle), findsOneWidget);
      expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);

      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(a.state.value.preparing, isFalse);
      expect(a.state.value.on, isFalse);
      expect(find.text('Turn off apocalypse mode?'), findsNothing);
      expect(find.text(offSubtitle), findsOneWidget);
      expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    },
  );

  testWidgets(
    'from post-apocalypse, Cancel keeps it on and Turn off clears both',
    (t) async {
      final a = _FakeApocalypse(
        const ApocalypseState(
          applies: true,
          on: true,
          preparing: true,
          lastSeen: 1,
        ),
      );
      await pumpSwitch(t, a);
      expect(find.text('Apocalypse mode'), findsOneWidget);
      expect(find.text(onSubtitle), findsOneWidget);
      expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);

      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      for (final s in [
        'Turn off apocalypse mode?',
        'Payments from your Post-Apocalypse wallet will use ECC again, and your other wallets can send and receive again. Only do this if you are sure ECC is still safe.',
        'It turns on again if a new apocalypse is detected.',
      ]) {
        expect(find.text(s), findsOneWidget);
      }
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect((a.state.value.on, a.state.value.preparing), (true, true));
      expect(find.text(onSubtitle), findsOneWidget);

      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      await t.tap(find.text('Turn off'));
      await t.pumpAndSettle();
      expect((a.state.value.on, a.state.value.preparing), (false, false));
      expect(find.text(offSubtitle), findsOneWidget);

      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect((a.state.value.on, a.state.value.preparing), (false, true));
      expect(find.text(preparingSubtitle), findsOneWidget);
    },
  );
}
