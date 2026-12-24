import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullRefreshIndicator, BullRefreshIndicatorState;
import 'package:network_pages/network_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/src/mempool_settings/presentation/mempool_settings_cubit.dart';
import 'package:network/src/mempool_settings/mempool_settings_view.dart';
import 'package:network/src/mempool_settings/presentation/mempool_server_row.dart';
import 'package:primitives/primitives.dart';

import '../fixtures.dart';

class _MempoolSettings extends MockCubit<MempoolSettingsState>
    implements MempoolSettingsCubit {}

void main() {
  testWidgets('Mempool has the atlas default server layout', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = MempoolServer.tryCreateCustom(
      url: 'https://mempool.bullbitcoin.com',
      network: BitcoinNetwork.mainnet,
    ).fold((server) => server, (failure) => fail('Invalid fixture: $failure'));
    final cubit = _MempoolSettings();
    when(() => cubit.state).thenReturn(
      MempoolSettingsState(
        defaultServer: MempoolServerRow(
          server,
          status: MempoolServerStatus.online,
        ),
      ),
    );
    when(() => cubit.loadData()).thenAnswer((_) async {});
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: networkTestLocalizationsDelegates,
        home: BlocProvider<MempoolSettingsCubit>.value(
          value: cubit,
          child: const MempoolSettingsView(),
        ),
      ),
    );
    final tile = find.byType(NetworkServerTile);
    final button = find.byType(NetworkAddServerButton);
    final data = tester.widget<NetworkServerTile>(tile).server;
    expect(
      (data.host, data.encrypted, data.showDragHandle),
      ('mempool.bullbitcoin.com', true, false),
    );
    for (final text in ['Online', 'Encrypted']) {
      expect(
        find.descendant(of: tile, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(tester.getRect(tile).left, 20);
    expect(tester.getSize(tile).width, 350);
    expect(
      tester.getBottomLeft(find.text('IN USE')).dy + 8,
      tester.getTopLeft(tile).dy,
    );
    expect(find.text('Encrypted'), findsOneWidget);
    expect(tester.getRect(button).left, 20);
    expect(tester.getSize(button).width, 350);
  });

  testWidgets('reports an app-bar refresh error through FlutterError', (
    tester,
  ) async {
    final cubit = _MempoolSettings();
    final failure = StateError('mempool refresh failed');
    when(() => cubit.state).thenReturn(const MempoolSettingsState());
    when(() => cubit.loadData()).thenAnswer((_) async {});
    when(cubit.refresh).thenAnswer((_) async => throw failure);
    await tester.pumpWidget(
      MaterialApp(
        theme: networkTestTheme(),
        localizationsDelegates: networkTestLocalizationsDelegates,
        home: BlocProvider<MempoolSettingsCubit>.value(
          value: cubit,
          child: const MempoolSettingsView(),
        ),
      ),
    );

    final reports = <FlutterErrorDetails>[];
    final uncaught = <Object>[];
    final previousHandler = FlutterError.onError;
    FlutterError.onError = reports.add;
    try {
      await runZonedGuarded(() async {
        final indicator = tester.state<BullRefreshIndicatorState>(
          find.byType(BullRefreshIndicator),
        );
        indicator.requestRefresh();
        await tester.pumpAndSettle();
      }, (error, _) => uncaught.add(error));
    } finally {
      FlutterError.onError = previousHandler;
    }
    expect(uncaught, isEmpty);
    expect(reports.map((report) => report.exception), [same(failure)]);
    expect(tester.takeException(), isNull);
    verify(cubit.refresh).called(1);
  });

  testWidgets('refreshes server status from a named action', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final cubit = _MempoolSettings();
      when(() => cubit.state).thenReturn(const MempoolSettingsState());
      when(() => cubit.loadData()).thenAnswer((_) async {});
      when(cubit.refresh).thenAnswer((_) async {});

      await tester.pumpWidget(
        MaterialApp(
          theme: networkTestTheme(),
          localizationsDelegates: networkTestLocalizationsDelegates,
          home: BlocProvider<MempoolSettingsCubit>.value(
            value: cubit,
            child: const MempoolSettingsView(),
          ),
        ),
      );

      final indicator = tester.state<BullRefreshIndicatorState>(
        find.byType(BullRefreshIndicator),
      );
      indicator.requestRefresh();
      await tester.pumpAndSettle();

      verify(cubit.refresh).called(1);
    } finally {
      semantics.dispose();
    }
  });
}
