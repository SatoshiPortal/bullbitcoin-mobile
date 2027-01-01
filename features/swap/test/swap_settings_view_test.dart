import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:swaps/swaps.dart'
    show
        AutoSwap,
        AutoswapUnsupportedNetworkFailure,
        SwapRouteOverride,
        SwapServer,
        SwapServerCredentials,
        SwapsBoltzRejectedFailure,
        SwapsBoltzUnavailableFailure,
        SwapsFailure,
        ZeroConfPolicy;
import 'package:bull_ui/bull_ui.dart'
    show
        BullAsyncStatus,
        BullButton,
        BullInputText,
        BullSwitch,
        BullTextFormField,
        bullUiLocalizationsDelegates;
import 'package:swap_pages/swap_pages.dart'
    show
        SwapLocalizations,
        SwapServerEditorContent,
        SwapServerTestContent,
        SwapsSettingsPage;
import 'package:bull_ui/testing.dart' show testBullExtensions;

import 'dart:async';

import 'package:swap_feature/src/presentation/swap_settings_cubit.dart';
import 'package:swap_feature/src/autoswap/presentation/autoswap_settings_cubit.dart';
import 'package:swap_feature/src/views/swap_settings_view.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _MockSwapSettingsCubit extends Mock implements SwapSettingsCubit {}

class _MockAutoSwapSettingsCubit extends Mock
    implements AutoSwapSettingsCubit {}

void main() {
  late _MockSwapSettingsCubit cubit;

  setUpAll(() => registerFallbackValue(const ZeroConfPolicy()));

  Finder switchNamed(String label) => find.byWidgetPredicate(
    (widget) => widget is BullSwitch && widget.semanticLabel == label,
  );

  Future<void> pump(
    WidgetTester tester,
    SwapSettingsState state, {
    AutoSwapSettingsState autoswapState = const AutoSwapSettingsState(
      failure: AutoswapUnsupportedNetworkFailure(),
    ),
  }) async {
    cubit = _MockSwapSettingsCubit();
    when(() => cubit.state).thenReturn(state);
    when(
      () => cubit.stream,
    ).thenAnswer((_) => StreamController<SwapSettingsState>.broadcast().stream);
    when(() => cubit.close()).thenAnswer((_) async {});
    when(() => cubit.setZeroConf(any())).thenAnswer((_) async {});
    final autoswap = _MockAutoSwapSettingsCubit();
    when(() => autoswap.state).thenReturn(autoswapState);
    when(() => autoswap.stream)
        .thenAnswer((_) => const Stream<AutoSwapSettingsState>.empty());
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: MultiBlocProvider(
          providers: [
            BlocProvider<SwapSettingsCubit>.value(value: cubit),
            BlocProvider<AutoSwapSettingsCubit>.value(value: autoswap),
          ],
          child: const SwapSettingsView(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SwapsSettingsPage), findsOneWidget);
  }

  testWidgets('an edited server form cannot test the saved configuration', (
    tester,
  ) async {
    await pump(
      tester,
      const SwapSettingsState(
        loaded: true,
        developerMode: true,
        swapServerEnvironment: NetworkEnv.mainnet,
      ),
    );
    when(() => cubit.checkSwapServer()).thenAnswer((_) async => null);
    await tester.tap(find.text('Swap server'));
    await tester.pumpAndSettle();
    final connectionTest = find.widgetWithText(BullButton, 'TEST CONNECTION');
    expect(tester.widget<BullButton>(connectionTest).disabled, isFalse);
    final fields = find.byType(TextField);
    for (final (index, value) in [
      (0, 'other.example.com'),
      (1, 'demo-user'),
      (2, 'demo-password'),
    ]) {
      final field = fields.at(index);
      await tester.enterText(field, value);
      await tester.pumpAndSettle();
      await tester.ensureVisible(connectionTest);
      expect(tester.widget<BullButton>(connectionTest).disabled, isTrue);
      await tester.tap(connectionTest);
      verifyNever(() => cubit.checkSwapServer());
      await tester.ensureVisible(field);
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(tester.widget<BullButton>(connectionTest).disabled, isFalse);
    }
  });

  testWidgets('auto swap is off until its warning has been accepted', (
    tester,
  ) async {
    await pump(
      tester,
      const SwapSettingsState(loaded: true),
      autoswapState: const AutoSwapSettingsState(
        settings: AutoSwap(enabled: true, showWarning: true),
      ),
    );
    final toggle = find.byWidgetPredicate(
      (widget) => widget is BullSwitch && widget.semanticLabel == 'Auto swap',
    );
    expect(tester.widget<BullSwitch>(toggle).value, isFalse);
    expect(find.text('Auto swap settings'), findsNothing);
  });

  for (final environment in [null, ...NetworkEnv.values]) {
    testWidgets(
      'custom swap editor admits only known historical network $environment',
      (tester) async {
        await pump(
          tester,
          SwapSettingsState(loaded: true, swapServerEnvironment: environment),
        );
        expect(
          find.text('Swap server'),
          environment == NetworkEnv.mainnet || environment == NetworkEnv.testnet
              ? findsOneWidget
              : findsNothing,
        );
      },
    );
  }

  for (final developerMode in [false, true]) {
    testWidgets('basic authentication is offered only in developer mode '
        '(developerMode: $developerMode)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(
        tester,
        SwapSettingsState(
          loaded: true,
          developerMode: developerMode,
          swapServerEnvironment: NetworkEnv.mainnet,
        ),
      );
      await tester.tap(find.text('Swap server'));
      await tester.pumpAndSettle();

      final matcher = developerMode ? findsOneWidget : findsNothing;
      expect(find.text('USERNAME'), matcher);
      expect(find.text('PASSWORD'), matcher);
      expect(find.byType(TextField), findsNWidgets(developerMode ? 3 : 1));
      final semantics = tester.ensureSemantics();
      try {
        final dialog = find.byType(SwapServerEditorContent);
        for (final label in [
          'Swap server',
          if (developerMode) ...['Username', 'Password'],
        ]) {
          final protected = label == 'Password';
          final field = find.byWidgetPredicate(
            (widget) => protected
                ? widget is BullTextFormField &&
                      widget.protectValue &&
                      widget.labelText == label
                : widget is BullInputText && widget.label == label,
          );
          final editor = find.descendant(
            of: field,
            matching: find.byType(EditableText),
          );
          final caption = find.text(label.toUpperCase());
          expect(caption, findsOneWidget);
          expect(
            find.descendant(of: dialog, matching: find.text(label)),
            findsNothing,
          );
          await tester.ensureVisible(caption);
          await tester.pumpAndSettle();
          final Rect bounds;
          if (protected) {
            // A protected editor lives inside the frame, not its decoration.
            bounds = tester.getRect(field);
          } else {
            final surface = InputDecorator.containerOf(tester.element(editor));
            if (surface == null) fail('Expected a painted box for $label');
            bounds = surface.localToGlobal(Offset.zero) & surface.size;
          }
          final captionBounds = tester.getRect(caption);
          expect(bounds.contains(captionBounds.topLeft), isTrue);
          expect(bounds.contains(captionBounds.bottomRight), isTrue);
          expect(
            captionBounds.bottom,
            lessThanOrEqualTo(tester.getRect(editor).top),
          );
          final node = tester.getSemantics(editor).getSemanticsData();
          expect(node.label, label);
          expect(node.flagsCollection.isTextField, isTrue);
          if (protected) {
            await tester.enterText(editor, 'synthetic-password');
            await tester.pumpAndSettle();
            final password = tester.getSemantics(editor).getSemanticsData();
            expect(password.label, 'Password');
            expect(password.flagsCollection.isObscured, isTrue);
            expect(password.value, isEmpty);
            expect(
              tester.widget<SwapServerEditorContent>(dialog).password?.value,
              'synthetic-password',
            );
          }
        }
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('stored credentials do not follow an edited server address', (
    tester,
  ) async {
    await pump(
      tester,
      SwapSettingsState(
        loaded: true,
        developerMode: true,
        swapServerEnvironment: NetworkEnv.mainnet,
        swapServer: SwapServer.mainnetDefault.withCredentials(
          const SwapServerCredentials(username: 'bull', password: 'secret'),
        ),
      ),
    );
    when(
      () => cubit.setSwapServer(
        any(),
        username: any(named: 'username'),
        password: any(named: 'password'),
      ),
    ).thenAnswer((_) async => null);
    await tester.tap(find.text('Swap server'));
    await tester.pumpAndSettle();
    expect(find.text('bull'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'other.example.com');
    await tester.pump();

    expect(find.text('bull'), findsNothing);
    final save = find.text('SAVE');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    verify(
      () =>
          cubit.setSwapServer('other.example.com', username: '', password: ''),
    ).called(1);
  });

  for (final (failure, title, detail) in <(SwapsFailure?, String, String)>[
    (
      null,
      'Connected',
      'The swap server accepted the request. Swaps can use it.',
    ),
    (
      const SwapsBoltzRejectedFailure('401'),
      'Refused by the server',
      'The swap server rejected the request. Check the username and password.',
    ),
    (
      const SwapsBoltzUnavailableFailure('offline'),
      'No answer',
      'The swap server could not be reached. Check the address and your '
          'connection.',
    ),
  ]) {
    testWidgets('the connection test stays in the server editor as "$title"', (
      tester,
    ) async {
      await pump(
        tester,
        const SwapSettingsState(
          loaded: true,
          swapServerEnvironment: NetworkEnv.mainnet,
        ),
      );
      final answer = Completer<SwapsFailure?>();
      when(() => cubit.checkSwapServer()).thenAnswer((_) => answer.future);

      await tester.tap(find.text('Swap server'));
      await tester.pumpAndSettle();
      final testConnection = find.text('TEST CONNECTION');
      await tester.ensureVisible(testConnection);
      await tester.tap(testConnection);
      await tester.pump();

      expect(find.text('TESTING…'), findsOneWidget);
      expect(find.byType(SwapServerTestContent), findsOneWidget);
      expect(
        find.widgetWithText(BullAsyncStatus, SwapServer.mainnetDefault.host),
        findsOneWidget,
      );

      answer.complete(failure);
      await tester.pumpAndSettle();

      verify(() => cubit.checkSwapServer()).called(1);
      expect(find.text(title), findsOneWidget);
      expect(find.text(detail), findsOneWidget);
      expect(find.text(SwapServer.mainnetDefault.host), findsWidgets);
      expect(find.text('TEST CONNECTION'), findsOneWidget);
    });
  }

  testWidgets('the swap provider is offered to every user', (tester) async {
    await pump(tester, const SwapSettingsState(loaded: true));
    when(() => cubit.setRouteOverride(SwapRouteOverride.exchange))
        .thenAnswer((_) async {});
    expect(find.text('Swap provider'), findsOneWidget);
    expect(find.text('Boltz'), findsOneWidget);
    expect(find.text('Trusted provider'), findsNothing);
    await tester.tap(find.text('Swap provider'));
    await tester.pumpAndSettle();
    expect(find.text('Trusted provider'), findsOneWidget);
    await tester.tap(find.text('Trusted provider'));
    await tester.pumpAndSettle();
    verify(() => cubit.setRouteOverride(SwapRouteOverride.exchange)).called(1);
  });

  testWidgets('the stored exchange choice is shown as the trusted provider', (
    tester,
  ) async {
    await pump(
      tester,
      const SwapSettingsState(
        loaded: true,
        routeOverride: SwapRouteOverride.exchange,
      ),
    );

    expect(find.text('Trusted provider'), findsOneWidget);
    expect(find.text('Boltz'), findsNothing);
  });

  testWidgets('there is no fallback switch', (tester) async {
    await pump(tester, const SwapSettingsState(loaded: true));

    expect(switchNamed('Fallback swap provider'), findsNothing);
    expect(find.text('Auto'), findsNothing);
  });

  testWidgets('the provider is not offered until the stored value is known', (
    tester,
  ) async {
    await pump(tester, const SwapSettingsState());

    expect(find.text('Swap provider'), findsNothing);
    verifyNever(() => cubit.setRouteOverride(SwapRouteOverride.exchange));
  });

  testWidgets('turning bitcoin zero-conf on asks first and stores it only '
      'once the risk is accepted', (tester) async {
    await pump(tester, const SwapSettingsState(loaded: true));
    final bitcoin = switchNamed('Accept unconfirmed Bitcoin payments');
    await tester.ensureVisible(bitcoin);

    await tester.tap(bitcoin);
    await tester.pumpAndSettle();
    expect(find.text('Accept unconfirmed payments?'), findsOneWidget);
    verifyNever(() => cubit.setZeroConf(any()));

    await tester.tap(find.text('KEEP IT OFF'));
    await tester.pumpAndSettle();
    verifyNever(() => cubit.setZeroConf(any()));

    await tester.tap(bitcoin);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ACCEPT THE RISK'));
    await tester.pumpAndSettle();
    verify(() => cubit.setZeroConf(const ZeroConfPolicy(bitcoin: true)))
        .called(1);
  });

  testWidgets('turning liquid zero-conf off needs no warning', (tester) async {
    await pump(tester, const SwapSettingsState(loaded: true));
    final liquid = switchNamed('Accept unconfirmed Liquid payments');
    await tester.ensureVisible(liquid);

    await tester.tap(liquid);
    await tester.pumpAndSettle();

    expect(find.text('Accept unconfirmed payments?'), findsNothing);
    verify(() => cubit.setZeroConf(const ZeroConfPolicy(liquid: false)))
        .called(1);
  });

  testWidgets('turning liquid zero-conf back on asks first', (tester) async {
    await pump(
      tester,
      const SwapSettingsState(
        loaded: true,
        zeroConf: ZeroConfPolicy(liquid: false),
      ),
    );
    final liquid = switchNamed('Accept unconfirmed Liquid payments');
    await tester.ensureVisible(liquid);

    await tester.tap(liquid);
    await tester.pumpAndSettle();

    expect(find.text('Accept unconfirmed payments?'), findsOneWidget);
    verifyNever(() => cubit.setZeroConf(any()));
  });
}
