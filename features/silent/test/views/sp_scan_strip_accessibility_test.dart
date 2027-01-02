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
import 'package:silent/src/domain/entities/sp_scan_status.dart';
import 'package:silent/src/domain/entities/sp_wallet_data.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/sp_router.dart';
import 'package:silent/src/views/sp_wallet_detail_view.dart';

import '../sp_cubit_harness.dart';

void main() {
  testWidgets('scan progress is a named 48 dp control that opens Scan', (
    tester,
  ) async {
    final notifications = StreamController<SpNotification>.broadcast();
    addTearDown(notifications.close);
    final harness = SpCubitHarness();
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => notifications.stream);
    when(() => harness.loadUsecase.execute()).thenAnswer(
      (_) async => Ok<SpWalletData, SilentFailure>(
        spWalletData(lastScannedHeight: 894800),
      ),
    );
    final cubit = harness.build();
    addTearDown(cubit.close);
    await cubit.load();
    final router = GoRouter(
      initialLocation: SpRoute.spWalletDetail.path,
      routes: [
        GoRoute(
          path: SpRoute.spWalletDetail.path,
          builder: (_, _) => BlocProvider.value(
            value: cubit,
            child: SpWalletDetailView(
              exitRedirectPath: '/',
              balanceBuilder: (_, _) => const SizedBox(height: 80),
            ),
          ),
        ),
        GoRoute(
          name: SpRoute.spScan.name,
          path: SpRoute.spScan.path,
          builder: (_, _) => const Scaffold(body: Text('Scan destination')),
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
    harness.scan(
      const SpScanStatus(
        activity: SpScanActivity.scanning,
        phase: SpScanPhase.receive,
        from: 894800,
        to: 895300,
        current: 894800,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Block 894800 / 895300'), findsOneWidget);
    final action = find.bySemanticsLabel('Scan\nBlock 894800 / 895300');
    expect(action, findsOneWidget);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(action),
      matchesSemantics(
        label: 'Scan\nBlock 894800 / 895300',
        value: '0%',
        isButton: true,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Scan destination'), findsOneWidget);
  });
}
