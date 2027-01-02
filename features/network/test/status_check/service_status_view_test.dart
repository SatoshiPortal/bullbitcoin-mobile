import 'dart:async';

import 'package:bull_ui/bull_ui.dart'
    show BullRefreshIndicator, BullRefreshIndicatorState;
import 'package:flutter_test/flutter_test.dart';
import 'package:network_pages/network_pages.dart' show ServiceStatusRow;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/src/status_check/domain/network_failure.dart';
import 'package:network/src/status_check/domain/check_service_status_usecase.dart';
import 'package:network/src/status_check/domain/service_status.dart';
import 'package:network/src/status_check/service_status_view.dart';
import 'package:network/src/status_check/status_session.dart';
import 'package:primitives/primitives.dart';

import '../fixtures.dart';

class _StatusCheck extends Mock implements CheckServiceStatusUsecase {}

void main() {
  testWidgets('the app bar joins the first service check on open', (
    tester,
  ) async {
    registerFallbackValue(const AllServicesStatus());
    registerFallbackValue((AllServicesStatus _) {});
    final check = _StatusCheck();
    final pending = Completer<Result<AllServicesStatus, NetworkFailure>>();
    when(
      () => check.execute(
        initialStatus: any(named: 'initialStatus'),
        onUpdate: any(named: 'onUpdate'),
      ),
    ).thenAnswer((_) => pending.future);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: networkTestLocalizationsDelegates,
        theme: networkTestTheme(),
        home: ServiceStatusView(status: buildNetworkStatus(() => check)),
      ),
    );

    final indicator = tester.state<BullRefreshIndicatorState>(
      find.byType(BullRefreshIndicator),
    );
    final initial = indicator.show();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    indicator.requestRefresh();
    expect(indicator.show(), same(initial));
    verify(
      () => check.execute(
        initialStatus: any(named: 'initialStatus'),
        onUpdate: any(named: 'onUpdate'),
      ),
    ).called(1);
    pending.complete(const Ok(AllServicesStatus()));
    await initial;
    await tester.pumpAndSettle();
    verifyNoMoreInteractions(check);
  });

  testWidgets('shows the Silent row only after confirmed admission', (
    tester,
  ) async {
    registerFallbackValue(const AllServicesStatus());
    registerFallbackValue((AllServicesStatus _) {});
    final check = _StatusCheck();
    const online = ServiceStatusInfo(status: ServiceStatus.online);
    var result = AllServicesStatus(
      internetConnection: online,
      bitcoinElectrum: online,
      liquidElectrum: online,
      payjoin: online,
      pricer: online,
      mempool: online,
      tor: const ServiceStatusInfo(status: ServiceStatus.offline),
      recoverbull: online,
      lastChecked: DateTime(2026, 12, 9, 9, 43),
    );
    when(
      () => check.execute(
        initialStatus: any(named: 'initialStatus'),
        onUpdate: any(named: 'onUpdate'),
      ),
    ).thenAnswer((_) async => Ok(result));
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: networkTestLocalizationsDelegates,
        theme: networkTestTheme(),
        home: ServiceStatusView(status: buildNetworkStatus(() => check)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Silent Payments'), findsNothing);
    final rows = tester.widgetList<ServiceStatusRow>(
      find.byType(ServiceStatusRow),
    );
    expect(rows.map((row) => row.label), [
      'Internet',
      'Bitcoin',
      'Liquid',
      'Payjoin',
      'Exchange rates',
      'Mempool',
      'Tor',
      'RecoverBull',
    ]);
    expect(rows.map((row) => row.status), [
      'Online',
      'Online',
      'Online',
      'Online',
      'Online',
      'Online',
      'Offline',
      'Online',
    ]);
    expect(find.text('Last checked: 09:43'), findsOneWidget);
    result = const AllServicesStatus(
      silent: ServiceStatusInfo(status: ServiceStatus.online),
    );
    final indicator = tester.state<BullRefreshIndicatorState>(
      find.byType(BullRefreshIndicator),
    );
    indicator.requestRefresh();
    await tester.pumpAndSettle();
    expect(find.text('Silent Payments'), findsOneWidget);
    result = const AllServicesStatus();
    indicator.requestRefresh();
    await tester.pumpAndSettle();
    expect(find.text('Silent Payments'), findsNothing);
  });

  testWidgets('a refused regtest login says where to enter it', (tester) async {
    registerFallbackValue(const AllServicesStatus());
    registerFallbackValue((AllServicesStatus _) {});
    final check = _StatusCheck();
    when(
      () => check.execute(
        initialStatus: any(named: 'initialStatus'),
        onUpdate: any(named: 'onUpdate'),
      ),
    ).thenAnswer(
      (_) async => const Ok(
        AllServicesStatus(
          pricer: ServiceStatusInfo(status: ServiceStatus.loginRefused),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: networkTestLocalizationsDelegates,
        theme: networkTestTheme(),
        home: ServiceStatusView(status: buildNetworkStatus(() => check)),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Wrong or missing regtest login. '
        'Enter it in Settings > Danger Zone > Regtest credentials.',
      ),
      findsOneWidget,
    );
    final prices = tester
        .widgetList<ServiceStatusRow>(find.byType(ServiceStatusRow))
        .singleWhere((row) => row.label == 'Exchange rates');
    expect(prices.status, 'Offline');
  });

  testWidgets('a localized refresh action checks service status again', (
    tester,
  ) async {
    registerFallbackValue(const AllServicesStatus());
    final check = _StatusCheck();
    when(
      () => check.execute(
        initialStatus: any(named: 'initialStatus'),
        onUpdate: any(named: 'onUpdate'),
      ),
    ).thenAnswer((_) async => const Ok(AllServicesStatus()));
    final status = buildNetworkStatus(() => check);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: const [Locale('fr')],
        localizationsDelegates: networkTestLocalizationsDelegates,
        theme: networkTestTheme(),
        home: ServiceStatusView(status: status),
      ),
    );
    await tester.pumpAndSettle();

    verify(
      () => check.execute(
        initialStatus: any(named: 'initialStatus'),
        onUpdate: any(named: 'onUpdate'),
      ),
    ).called(1);

    final indicator = tester.state<BullRefreshIndicatorState>(
      find.byType(BullRefreshIndicator),
    );
    indicator.requestRefresh();
    await tester.pumpAndSettle();
    verify(
      () => check.execute(
        initialStatus: any(named: 'initialStatus'),
        onUpdate: any(named: 'onUpdate'),
      ),
    ).called(1);
  });
}
