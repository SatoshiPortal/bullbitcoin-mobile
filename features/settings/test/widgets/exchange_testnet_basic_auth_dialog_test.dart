import 'dart:async';

import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;
import 'package:settings/testing.dart';

class _MockSettingsCubit extends Mock implements SettingsCubit {}

void main() {
  late _MockSettingsCubit cubit;
  late StreamController<SettingsState> states;

  SettingsState testnetSuperuserState({
    String? username = 'alice',
    String? password = 'secret-password',
  }) => SettingsState(
    storedSettings: const SettingsEntity(
      environment: Environment.testnet,
      bitcoinUnit: BitcoinUnit.btc,
      language: Language.unitedStatesEnglish,
      currencyCode: 'CAD',
      hideAmounts: false,
      isSuperuser: true,
    ),
    exchangeTestnetBasicAuthUsername: username,
    exchangeTestnetBasicAuthPassword: password,
  );

  setUp(() {
    cubit = _MockSettingsCubit();
    states = StreamController<SettingsState>.broadcast();
    when(() => cubit.state).thenReturn(testnetSuperuserState());
    when(() => cubit.stream).thenAnswer((_) => states.stream);
    when(
      () => cubit.setExchangeTestnetBasicAuth(
        username: any(named: 'username'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async {});
  });

  tearDown(() => states.close());

  Future<void> openDialog(
    WidgetTester tester, {
    Size surfaceSize = const Size(400, 800),
    double textScaleFactor = 1.0,
    Future<void> Function(BuildContext) show =
        showExchangeTestnetBasicAuthDialog,
  }) async {
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    late BuildContext hostContext;
    await tester.pumpWidget(
      BlocProvider<SettingsCubit>.value(
        value: cubit,
        child: MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: settingsTestLocalizationsDelegates,
          supportedLocales: SettingsLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScaleFactor)),
            child: child ?? const SizedBox.shrink(),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );

    unawaited(show(hostContext));
    await tester.pumpAndSettle();
  }

  testWidgets('prefills credentials and obscures password with reveal toggle', (
    tester,
  ) async {
    await openDialog(tester);

    final fields = tester.widgetList<EditableText>(find.byType(EditableText));
    expect(fields.length, 2);
    expect(fields.first.controller.text, 'alice');
    expect(fields.last.controller.text, 'secret-password');
    expect(fields.last.obscureText, isTrue);

    final toggle = find.byTooltip('Show password');
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();

    final revealed = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .last;
    expect(revealed.obscureText, isFalse);
    expect(find.byTooltip('Hide password'), findsOneWidget);
  });

  testWidgets(
    'associates labels with editable fields and names route with header title',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await openDialog(tester);

        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                w.properties.namesRoute == true &&
                w.properties.header == true,
          ),
          findsOneWidget,
        );

        final usernameField = find.descendant(
          of: find.bySemanticsLabel('Username'),
          matching: find.byType(EditableText),
        );
        final passwordField = find.descendant(
          of: find.bySemanticsLabel('Password'),
          matching: find.byType(EditableText),
        );
        expect(usernameField, findsOneWidget);
        expect(passwordField, findsOneWidget);

        expect(
          tester.getSemantics(usernameField),
          isSemantics(isTextField: true, label: 'Username', value: 'alice'),
        );
        expect(
          tester.getSemantics(passwordField),
          isSemantics(
            isTextField: true,
            isObscured: true,
            label: 'Password',
            value: '',
          ),
        );
        await tester.tap(find.bySemanticsLabel('Show password'));
        await tester.pump();
        expect(tester.widget<EditableText>(passwordField).obscureText, isFalse);
        expect(
          tester.getSemantics(passwordField),
          isSemantics(
            isTextField: true,
            isObscured: true,
            label: 'Password',
            value: '',
          ),
        );
        expect(find.bySemanticsLabel('Hide password'), findsOneWidget);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('pops the dialog when testnet or superuser turns off', (
    tester,
  ) async {
    await openDialog(tester);
    expect(find.byType(Dialog), findsOneWidget);

    const mainnetState = SettingsState(
      storedSettings: SettingsEntity(
        environment: Environment.mainnet,
        bitcoinUnit: BitcoinUnit.btc,
        language: Language.unitedStatesEnglish,
        currencyCode: 'CAD',
        hideAmounts: false,
        isSuperuser: true,
      ),
    );
    when(() => cubit.state).thenReturn(mainnetState);
    states.add(mainnetState);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('does not overflow at textScaler 2.0 on a 320 dp wide screen', (
    tester,
  ) async {
    await openDialog(
      tester,
      surfaceSize: const Size(320, 640),
      textScaleFactor: 2.0,
    );

    expect(find.byType(OverflowBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the regtest dialog edits only the regtest login', (
    tester,
  ) async {
    when(() => cubit.state).thenReturn(
      const SettingsState(
        storedSettings: SettingsEntity(
          environment: Environment.regtest,
          bitcoinUnit: BitcoinUnit.btc,
          language: Language.unitedStatesEnglish,
          currencyCode: 'CAD',
          hideAmounts: false,
          isSuperuser: true,
        ),
        exchangeTestnetBasicAuthUsername: 'alice',
        exchangeTestnetBasicAuthPassword: 'secret-password',
        regtestBasicAuthUsername: 'bob',
        regtestBasicAuthPassword: 'regtest-password',
      ),
    );
    when(
      () => cubit.setRegtestBasicAuth(
        username: any(named: 'username'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async {});

    await openDialog(tester);
    expect(find.byType(EditableText), findsNothing);

    await openDialog(tester, show: showRegtestBasicAuthDialog);
    expect(find.text('Regtest credentials'), findsOneWidget);
    expect(
      find.text("Login for Bull Bitcoin's regtest servers."),
      findsOneWidget,
    );
    final fields = tester.widgetList<EditableText>(find.byType(EditableText));
    expect(fields.map((field) => field.controller.text), [
      'bob',
      'regtest-password',
    ]);

    await tester.tap(find.text('SAVE'));
    await tester.pumpAndSettle();
    verify(
      () => cubit.setRegtestBasicAuth(
        username: 'bob',
        password: 'regtest-password',
      ),
    ).called(1);
    verifyNever(
      () => cubit.setExchangeTestnetBasicAuth(
        username: any(named: 'username'),
        password: any(named: 'password'),
      ),
    );
    expect(find.byType(EditableText), findsNothing);
  });
}
