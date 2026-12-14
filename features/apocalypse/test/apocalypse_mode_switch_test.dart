import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegates;
import 'package:bull_ui/testing.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeApocalypse implements Apocalypse {
  final ValueNotifier<ApocalypseState> _state;
  final ValueNotifier<bool> _sendingOff;
  final ValueNotifier<bool> _dismissed = ValueNotifier(false);

  _FakeApocalypse(ApocalypseState initial)
    : _state = ValueNotifier(initial),
      _sendingOff = ValueNotifier(initial.active) {
    _state.addListener(() => _sendingOff.value = _state.value.active);
  }

  @override
  ValueListenable<ApocalypseState> get state => _state;

  @override
  ValueListenable<bool> get sendingOff => _sendingOff;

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

  Future<void> _set(bool on) async => _state.value = ApocalypseState(
    applies: _state.value.applies,
    on: on,
    lastSeen: _state.value.lastSeen,
  );

  @override
  Future<void> turnOff() => _set(false);

  @override
  Future<void> turnOn() => _set(true);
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

  testWidgets(
    'hidden when not applicable, shown when applicable with lastSeen null or 0, and turns on without sheet',
    (t) async {
      const offSubtitle =
          'Payments use ECC. It turns on by itself if an apocalypse is detected.';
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
      expect(a.state.value.on, isTrue);
      expect(find.text('Turn off apocalypse mode?'), findsNothing);
    },
  );

  testWidgets('Cancel leaves mode on and Turn off turns it off', (t) async {
    final a = _FakeApocalypse(
      const ApocalypseState(applies: true, on: true, lastSeen: 1),
    );
    await pumpSwitch(t, a);
    expect(find.text('Apocalypse mode'), findsOneWidget);
    expect(
      find.text(
        "Payments use post-quantum signatures; other wallets can't send.",
      ),
      findsOneWidget,
    );
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    for (final s in [
      'Turn off apocalypse mode?',
      'Payments from your Post-Apocalypse wallet will use ECC again, and your other wallets can send again. Only do this if you are sure ECC is still safe.',
      'It turns on again if a new apocalypse is detected.',
    ]) {
      expect(find.text(s), findsOneWidget);
    }
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(a.state.value.on, isTrue);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    await t.tap(find.text('Turn off'));
    await t.pumpAndSettle();
    expect(a.state.value.on, isFalse);
    expect(
      find.text(
        'Payments use ECC. It turns on by itself if an apocalypse is detected.',
      ),
      findsOneWidget,
    );
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(a.state.value.on, isTrue);
  });
}
