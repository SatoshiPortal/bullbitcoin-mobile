import 'dart:async';

import '../fixtures.dart';

import 'package:network/src/electrum_settings/electrum_settings_view.dart';
import 'package:network/src/electrum_settings/presentation/electrum_settings_bloc.dart';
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
  Stream<ElectrumSettingsState>? updates,
}) async {
  final electrumBloc = _MockElectrumSettingsBloc();
  when(() => electrumBloc.state).thenReturn(const ElectrumSettingsState());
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
        theme: networkTestTheme(),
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

    expect(find.text('Bitcoin'), findsOneWidget);
    expect(find.text('Liquid'), findsOneWidget);
    expect(find.text('Tor'), findsNothing);
  });

  testWidgets('reloads the selected chain from a named action', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final updates = StreamController<ElectrumSettingsState>.broadcast();
      addTearDown(updates.close);
      final bloc = await _pumpScreen(tester, updates: updates.stream);
      final action = find.byTooltip('Refresh servers');
      expect(tester.getSize(action).shortestSide, greaterThanOrEqualTo(48));

      await tester.tap(action);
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
}
