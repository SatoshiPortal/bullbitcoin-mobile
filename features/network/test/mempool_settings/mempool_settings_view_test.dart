import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/src/mempool_settings/presentation/mempool_settings_cubit.dart';
import 'package:network/src/mempool_settings/mempool_settings_view.dart';

import '../fixtures.dart';

class _MempoolSettings extends MockCubit<MempoolSettingsState>
    implements MempoolSettingsCubit {}

void main() {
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
        await tester.tap(find.byTooltip('Refresh servers'));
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

      final action = find.byTooltip('Refresh servers');
      expect(tester.getSize(action).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(action);
      await tester.pumpAndSettle();

      verify(cubit.refresh).called(1);
    } finally {
      semantics.dispose();
    }
  });
}
