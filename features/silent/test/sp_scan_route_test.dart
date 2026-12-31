import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/localizations.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/domain/entities/sp_wallet_data.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/presentation/sp_setup_cubit.dart';
import 'package:silent/src/presentation/sp_setup_state.dart';
import 'package:silent/src/sp_router.dart';
import 'package:silent/src/views/sp_scan_view.dart';
import 'package:silent/src/views/sp_setup_view.dart';
import 'package:silent/src/views/sp_wallet_detail_view.dart';

import 'sp_cubit_harness.dart';

class _SetupCubit extends Cubit<SpSetupState> implements SpSetupCubit {
  _SetupCubit()
    : super(const SpSetupState(scanStart: SpScanStart.earlierBlock));

  void finish() => emit(state.copyWith(created: true));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Back on Scan after an import returns to the wallet', (
    tester,
  ) async {
    final notifications = StreamController<SpNotification>.broadcast();
    addTearDown(notifications.close);
    final harness = SpCubitHarness();
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => notifications.stream);
    when(() => harness.loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        spWalletData(lastScannedHeight: 100, chainTip: 200),
      ),
    );
    final setup = _SetupCubit();
    addTearDown(setup.close);
    final router = GoRouter(
      initialLocation: '/home',
      // The app decides every navigation asynchronously.
      onEnter: (_, _, _, _) async {
        await Future<void>.delayed(const Duration(milliseconds: 1));
        return const Allow();
      },
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const SizedBox()),
        GoRoute(
          path: SpSetupRoute.spSetup.path,
          builder: (_, _) => BlocProvider<SpSetupCubit>.value(
            value: setup,
            child: const SpSetupView(successRedirectPath: '/home'),
          ),
        ),
        SpRouter.route(
          createCubit: harness.build,
          createSettingsCubit: () => throw UnimplementedError(),
          openSend: (_) {},
          exitRedirectPath: '/home',
          balanceBuilder: (_, _) => const SizedBox(height: 80),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...SilentLocalizations.localizationsDelegates,
        ],
        supportedLocales: SilentLocalizations.supportedLocales,
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    unawaited(router.push(SpSetupRoute.spSetup.path));
    await settle();
    setup.finish();
    await settle();
    expect(find.byType(SpScanView), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await settle();

    expect(find.byType(SpScanView), findsNothing);
    expect(find.byType(SpWalletDetailView), findsOneWidget);
    expect(find.byType(SpSetupView), findsNothing);
  });
}
