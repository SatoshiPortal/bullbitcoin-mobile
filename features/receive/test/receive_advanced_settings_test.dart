import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAdvancedSettingsSheet,
        ReceiveLocalizations,
        ReceiveNewAddressTile,
        ReceivePayjoinTile;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:label_editor/label_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, ScriptType;
import 'package:receive/receive.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/widgets/receive_advanced_settings.dart';

class _FakeBloc extends Fake implements ReceiveBloc {
  _FakeBloc(this.state);

  @override
  final ReceiveState state;

  final events = <ReceiveEvent>[];

  @override
  Stream<ReceiveState> get stream => const Stream.empty();

  @override
  bool get isClosed => false;

  @override
  void add(ReceiveEvent event) => events.add(event);

  @override
  Future<Set<String>> fetchDistinctLabels() async => {};
}

ReceiveWallet _wallet(int balanceSat) => ReceiveWallet(
  id: 'w1',
  network: BitcoinNetwork.mainnet,
  scriptType: ScriptType.bip84,
  signsLocally: true,
  balanceSat: BigInt.from(balanceSat),
  confirmedBalanceSat: BigInt.from(balanceSat),
);

void main() {
  late _FakeBloc bloc;
  late List<BuildContext> opened;

  Future<void> pump(
    WidgetTester tester, {
    Locale? locale,
    int balanceSat = 0,
  }) async {
    bloc = _FakeBloc(
      ReceiveState(
        type: ReceiveType.bitcoin,
        wallet: _wallet(balanceSat),
        wallets: [_wallet(balanceSat)],
        payjoinGloballyEnabled: true,
      ),
    );
    opened = [];
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        theme: AppTheme.themeData(AppThemeType.dark),
        localizationsDelegates: const [
          ...bullUiLocalizationsDelegates,
          ReceiveLocalizations.delegate,
          LabelEditorLocalizations.delegate,
        ],
        supportedLocales: ReceiveLocalizations.supportedLocales,
        home: BlocProvider<ReceiveBloc>.value(
          value: bloc,
          child: Scaffold(
            body: ReceiveAdvancedSettings(openPayjoinSettings: opened.add),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the private label caption is inside the message field', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await pump(tester);
      final editor = find.descendant(
        of: find.byType(BullInputText),
        matching: find.byType(EditableText),
      );
      final label = find.text('PRIVATE LABEL');
      expect(label, findsOneWidget);
      expect(find.text('Private label'), findsNothing);
      expect(find.text('Optional, only you can see it'), findsOneWidget);
      final surface = InputDecorator.containerOf(tester.element(editor));
      if (surface == null) fail('Expected a painted message field');
      final bounds = surface.localToGlobal(Offset.zero) & surface.size;
      final caption = tester.getRect(label);
      expect(bounds.contains(caption.topLeft), isTrue);
      expect(bounds.contains(caption.bottomRight), isTrue);
      expect(caption.bottom, lessThanOrEqualTo(tester.getRect(editor).top));
      final node = tester.getSemantics(editor).getSemanticsData();
      expect(node.label, 'Private label');
      expect(node.hint, 'Optional, only you can see it');
      expect(node.flagsCollection.isTextField, isTrue);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('a long press on Payjoin opens the Payjoin settings', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);

    expect(find.byType(ReceiveAdvancedSettingsSheet), findsOneWidget);
    expect(find.byType(ReceivePayjoinTile), findsOneWidget);
    expect(find.byType(ReceiveNewAddressTile), findsOneWidget);
    expect(find.text('Payjoin settings'), findsNothing);
    final payjoin = find.text('Payjoin');
    expect(payjoin, findsOneWidget);
    expect(
      tester.getSemantics(payjoin),
      isSemantics(
        hasLongPressAction: true,
        onLongPressHint: 'Payjoin settings',
      ),
    );

    await tester.longPress(payjoin);
    await tester.pump();

    expect(opened, hasLength(1));
    semantics.dispose();
  });

  testWidgets('an empty wallet shows Payjoin off and a tap says why', (
    tester,
  ) async {
    await pump(tester);

    // The setting is on, yet nothing can be contributed.
    expect(bloc.state.payjoinGloballyEnabled, isTrue);
    expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isFalse);

    await tester.tap(find.byType(BullSwitch));
    await tester.pump();

    expect(
      find.text('This wallet needs bitcoin before it can use Payjoin'),
      findsOneWidget,
    );
    expect(bloc.events.whereType<ReceivePayjoinToggled>(), isEmpty);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a funded wallet shows the Payjoin setting and changes it', (
    tester,
  ) async {
    await pump(tester, balanceSat: 1000);

    expect(tester.widget<BullSwitch>(find.byType(BullSwitch)).value, isTrue);

    await tester.tap(find.byType(BullSwitch));
    await tester.pump();

    expect(bloc.events.whereType<ReceivePayjoinToggled>(), hasLength(1));
  });

  testWidgets('the recipient message does not accept line breaks', (
    tester,
  ) async {
    await pump(tester);

    final field = find.byType(EditableText);
    expect(field, findsOneWidget);
    expect(
      tester.widget<EditableText>(field).textInputAction,
      TextInputAction.done,
    );

    await tester.enterText(field, 'rent\nmarch');
    await tester.pump();

    expect(tester.widget<EditableText>(field).controller.text, 'rentmarch');
    expect(bloc.events.whereType<ReceiveNoteChanged>().map((e) => e.note), [
      'rentmarch',
    ]);
  });

  for (final locale in ['en', 'fr', 'bn', 'ar', 'ru']) {
    testWidgets(
      'a rejected note reads as the label editor words it in $locale',
      (tester) async {
        await pump(tester, locale: Locale(locale));
        final field = find.byType(EditableText);
        for (final note in ['a' * 51, 'a{b', 'a\tb']) {
          await tester.enterText(field, note);
          await tester.pump();
          final expected = LabelEditor.validateNote(
            tester.element(find.byType(ReceiveAdvancedSettingsSheet)),
            note,
          );
          expect(expected, isNotNull, reason: note);
          expect(find.text(expected ?? ''), findsOneWidget, reason: note);
        }
        // A valid note clears it.
        await tester.enterText(field, 'rent');
        await tester.pump();
        expect(find.textContaining('50'), findsNothing);
      },
    );
  }
}
