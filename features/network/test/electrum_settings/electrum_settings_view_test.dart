import 'dart:async';

import '../fixtures.dart';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullRefreshIndicator, BullRefreshIndicatorState;
import 'package:network_pages/network_pages.dart'
    show NetworkAddServerButton, NetworkServerTile;
import 'package:electrum/electrum.dart';
import 'package:network/src/electrum_settings/electrum_settings_view.dart';
import 'package:network/src/electrum_settings/presentation/electrum_server_view_model.dart';
import 'package:network/src/electrum_settings/presentation/electrum_settings_bloc.dart';
import 'package:network/src/electrum_settings/widgets/server_list_item.dart';
import 'package:network/src/tor_settings/presentation/tor_settings_cubit.dart';
import 'package:network/generated/l10n/network_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockElectrumSettingsBloc extends Mock implements ElectrumSettingsBloc {}

class _MockTorSettingsCubit extends Mock implements TorSettingsCubit {}

Future<ElectrumSettingsBloc> _pumpScreen(
  WidgetTester tester, {
  ElectrumSettingsState state = const ElectrumSettingsState(),
  ThemeData? theme,
  Stream<ElectrumSettingsState>? updates,
}) async {
  final electrumBloc = _MockElectrumSettingsBloc();
  when(() => electrumBloc.state).thenReturn(state);
  when(
    () => electrumBloc.stream,
  ).thenAnswer((_) => updates ?? const Stream<ElectrumSettingsState>.empty());
  final torCubit = _MockTorSettingsCubit();
  when(() => torCubit.state).thenReturn(const TorSettingsState());
  when(() => torCubit.stream)
      .thenAnswer((_) => const Stream<TorSettingsState>.empty());

  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<ElectrumSettingsBloc>.value(value: electrumBloc),
        BlocProvider<TorSettingsCubit>.value(value: torCubit),
      ],
      child: MaterialApp(
        theme: theme ?? networkTestTheme(),
        localizationsDelegates: networkTestLocalizationsDelegates,
        supportedLocales: NetworkLocalizations.supportedLocales,
        home: const ElectrumSettingsView(),
      ),
    ),
  );
  return electrumBloc;
}

void main() {
  setUpAll(
    () => registerFallbackValue(const ElectrumSettingsLoaded(isLiquid: false)),
  );

  testWidgets('keeps network selection limited to Bitcoin and Liquid', (
    tester,
  ) async {
    await _pumpScreen(tester);

    expect(find.text('BITCOIN'), findsOneWidget);
    expect(find.text('LIQUID'), findsOneWidget);
    expect(find.text('Tor'), findsNothing);
  });

  testWidgets('Electrum has the atlas default server layout', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpScreen(
      tester,
      theme: AppTheme.themeData(AppThemeType.light),
      state: const ElectrumSettingsState(
        defaultServers: [
          ElectrumServerViewModel(
            url: 'ssl://fulcrum.bullbitcoin.com:50002',
            network: ElectrumServerNetwork.bitcoinMainnet,
            status: ElectrumServerStatus.online,
            priority: 0,
          ),
          ElectrumServerViewModel(
            url: 'ssl://wes.bullbitcoin.com:50002',
            network: ElectrumServerNetwork.bitcoinMainnet,
            status: ElectrumServerStatus.online,
            priority: 1,
          ),
        ],
      ),
    );
    final tiles = find.byType(NetworkServerTile);
    final tile = tiles.first;
    final button = find.byType(NetworkAddServerButton);
    final data = tester.widget<NetworkServerTile>(tile).server;
    expect(
      (
        data.title,
        data.originLabel,
        data.statusLabel,
        data.badgeLabel,
        data.showDragHandle,
      ),
      (
        'fulcrum.bullbitcoin.com:50002',
        'Default',
        'Online',
        'Encrypted',
        false,
      ),
    );
    expect(
      tester.widget<NetworkServerTile>(tiles.last).server.title,
      'wes.bullbitcoin.com:50002',
    );
    expect(tester.getRect(tile).left, 20);
    expect(tester.getSize(tile).width, 350);
    expect(
      tester.getBottomLeft(find.text('IN USE')).dy + 8,
      tester.getTopLeft(tile).dy,
    );
    expect(find.text('Default Servers'), findsNothing);
    expect(
      find.text(
        'Your wallet syncs through these servers. Add your own to stop relying on ours.',
      ),
      findsOneWidget,
    );
    expect(tester.getRect(button).left, 20);
    expect(tester.getSize(button).width, 350);
  });

  testWidgets('reloads the selected chain from a named action', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final updates = StreamController<ElectrumSettingsState>.broadcast();
      addTearDown(updates.close);
      final bloc = await _pumpScreen(tester, updates: updates.stream);
      final indicator = tester.state<BullRefreshIndicatorState>(
        find.byType(BullRefreshIndicator),
      );
      indicator.requestRefresh();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final event = verify(() => bloc.add(captureAny())).captured.single;
      expect(
        event,
        isA<ElectrumSettingsLoaded>().having(
          (event) => event.isLiquid,
          'isLiquid',
          false,
        ),
      );
      updates.add(const ElectrumSettingsState());
      await tester.pumpAndSettle();
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('dragging a custom server reorders without refreshing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bloc = await _pumpScreen(
      tester,
      state: const ElectrumSettingsState(
        customServers: [
          ElectrumServerViewModel(
            url: 'ssl://one.example.com:50002',
            network: ElectrumServerNetwork.bitcoinMainnet,
            status: ElectrumServerStatus.online,
            priority: 0,
          ),
          ElectrumServerViewModel(
            url: 'ssl://two.example.com:50002',
            network: ElectrumServerNetwork.bitcoinMainnet,
            status: ElectrumServerStatus.online,
            priority: 1,
          ),
        ],
      ),
    );
    Finder server(String url) => find.byWidgetPredicate(
      (widget) => widget is ServerListItem && widget.key == ValueKey(url),
    );
    final first = server('ssl://one.example.com:50002');
    final last = server('ssl://two.example.com:50002');
    final start = tester.getCenter(first);
    final travel = tester.getBottomLeft(last).dy - start.dy + 10;
    final touch = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 650));
    for (var i = 0; i < 8; i++) {
      await touch.moveBy(Offset(0, travel / 8));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pump(const Duration(milliseconds: 350));
    await touch.up();
    await tester.pumpAndSettle();
    expect(
      verify(() => bloc.add(captureAny())).captured.single,
      isA<ElectrumCustomServersPrioritized>()
          .having((event) => event.movedFromListIndex, 'old index', 0)
          .having((event) => event.movedToListIndex, 'new index', 2),
    );
    expect(find.byKey(const ValueKey('bull-refresh-mark')), findsNothing);
  });
}
