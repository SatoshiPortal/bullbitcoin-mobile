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

ReceiveWallet _wallet() => ReceiveWallet(
  id: 'w1',
  network: BitcoinNetwork.mainnet,
  scriptType: ScriptType.bip84,
  signsLocally: true,
  balanceSat: BigInt.zero,
  confirmedBalanceSat: BigInt.zero,
);

void main() {
  late _FakeBloc bloc;
  late List<BuildContext> opened;

  Future<void> pump(WidgetTester tester, {Locale? locale}) async {
    bloc = _FakeBloc(
      ReceiveState(
        type: ReceiveType.bitcoin,
        wallet: _wallet(),
        wallets: [_wallet()],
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
