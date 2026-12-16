import 'package:bloc_test/bloc_test.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/pages.dart';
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
      (data.title, data.statusLabel, data.badgeLabel, data.showDragHandle),
      ('mempool.bullbitcoin.com', 'Online', 'Encrypted', false),
    );
    expect(tester.getRect(tile).left, 16);
    expect(tester.getSize(tile).width, 358);
    expect(
      tester.getBottomLeft(find.text('Default Server')).dy + 8,
      tester.getTopLeft(tile).dy,
    );
    expect(tester.getRect(button).left, 16);
    expect(tester.getSize(button).width, 358);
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

      final action = find.byTooltip('Refresh servers');
      expect(tester.getSize(action).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(action);

      verify(cubit.refresh).called(1);
    } finally {
      semantics.dispose();
    }
  });
}
