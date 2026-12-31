import 'package:bloc_test/bloc_test.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:network_pages/network_pages.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:network/src/mempool_settings/presentation/mempool_settings_cubit.dart';
import 'package:network/src/mempool_settings/widgets/set_custom_server_bottom_sheet.dart';

import '../fixtures.dart';

class _MempoolSettings extends MockCubit<MempoolSettingsState>
    implements MempoolSettingsCubit {}

void main() {
  Future<_MempoolSettings> pumpSheet(WidgetTester tester) async {
    final cubit = _MempoolSettings();
    when(() => cubit.state).thenReturn(const MempoolSettingsState());
    when(() => cubit.clearError()).thenReturn(null);
    when(() => cubit.setCustomServer(any(), enableSsl: any(named: 'enableSsl')))
        .thenAnswer((_) async => true);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: networkTestLocalizationsDelegates,
        home: Scaffold(
          body: BlocProvider<MempoolSettingsCubit>.value(
            value: cubit,
            child: const SetCustomServerBottomSheet(),
          ),
        ),
      ),
    );
    return cubit;
  }

  testWidgets(
    'submitting right after typing uses the SSL the address implies',
    (tester) async {
      final cubit = await pumpSheet(tester);

      await tester.enterText(
        find.byType(TextFormField),
        'http://mempool.example.invalid',
      );
      // No pump in between: the submission must not depend on a rebuild.
      tester
          .widget<NetworkServerSubmitButton>(
            find.byType(NetworkServerSubmitButton),
          )
          .onSubmit();
      await tester.pump();

      verify(
        () => cubit.setCustomServer(
          'http://mempool.example.invalid',
          enableSsl: false,
        ),
      ).called(1);
    },
  );

  testWidgets('shows the auto-detected note and the implied SSL state', (
    tester,
  ) async {
    await pumpSheet(tester);

    await tester.enterText(
      find.byType(TextFormField),
      'https://mempool.example.invalid',
    );
    await tester.pump();

    expect(find.textContaining('(Auto-detected)'), findsOneWidget);
  });
}
