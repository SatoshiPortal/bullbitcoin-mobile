import 'package:bull_ui/bull_ui.dart'
    show BullButton, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:silent/localizations.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:silent/src/presentation/sp_state.dart';
import 'package:silent/src/sp_router.dart';
import 'package:silent/src/views/sp_header_validation_view.dart';

class _MockSpCubit extends Mock implements SpCubit {}

final _servers = find.byWidgetPredicate(
  (widget) => widget is BullButton && widget.label == 'Server settings',
);

void main() {
  late _MockSpCubit cubit;

  void seed(SpHeaderValidationStatus status) {
    when(() => cubit.state).thenReturn(SpState(headerValidationStatus: status));
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
  }

  // `initial` is where the app starts; settings offers a way into header
  // validation, as the real settings list does.
  Future<GoRouter> pump(WidgetTester tester, {required SpRoute initial}) async {
    final router = GoRouter(
      initialLocation: initial.path,
      routes: [
        GoRoute(
          name: SpRoute.spSettings.name,
          path: SpRoute.spSettings.path,
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  context.pushNamed(SpRoute.spHeaderValidation.name),
              child: const Text('Settings destination'),
            ),
          ),
        ),
        GoRoute(
          name: SpRoute.spHeaderValidation.name,
          path: SpRoute.spHeaderValidation.path,
          builder: (_, _) => BlocProvider<SpCubit>.value(
            value: cubit,
            child: const SpHeaderValidationView(),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...SilentLocalizations.localizationsDelegates,
        ],
        supportedLocales: SilentLocalizations.supportedLocales,
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  setUp(() => cubit = _MockSpCubit());

  for (final status in [
    SpHeaderValidationStatus.idle,
    SpHeaderValidationStatus.validating,
    SpHeaderValidationStatus.reconnecting,
    SpHeaderValidationStatus.valid,
  ]) {
    testWidgets('offers no server action while ${status.name}', (tester) async {
      seed(status);
      await pump(tester, initial: SpRoute.spHeaderValidation);

      expect(_servers, findsNothing);
    });
  }

  for (final status in [
    SpHeaderValidationStatus.failed,
    SpHeaderValidationStatus.invalidChain,
  ]) {
    testWidgets('opens settings from the server action when ${status.name}', (
      tester,
    ) async {
      seed(status);
      final router = await pump(tester, initial: SpRoute.spHeaderValidation);

      await tester.tap(_servers);
      await tester.pumpAndSettle();

      expect(find.text('Settings destination'), findsOneWidget);
      // Settings sits on top of header validation.
      expect(router.canPop(), isTrue);
    });
  }

  testWidgets('returns to the settings underneath instead of stacking them', (
    tester,
  ) async {
    seed(SpHeaderValidationStatus.failed);
    final router = await pump(tester, initial: SpRoute.spSettings);
    await tester.tap(find.text('Settings destination'));
    await tester.pumpAndSettle();
    expect(find.byType(SpHeaderValidationView), findsOneWidget);

    await tester.tap(_servers);
    await tester.pumpAndSettle();

    expect(find.text('Settings destination'), findsOneWidget);
    expect(find.byType(SpHeaderValidationView), findsNothing);
    // The original settings route is the only one left.
    expect(router.canPop(), isFalse);
  });
}
