import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:swap_pages/swap_pages.dart'
    show AutoSwapSettingsPage, SwapLocalizations;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:swap_feature/src/autoswap/autoswap_settings_view.dart';
import 'package:swap_feature/src/autoswap/presentation/autoswap_settings_cubit.dart';

class _MockAutoSwapSettingsCubit extends Mock
    implements AutoSwapSettingsCubit {}

void main() {
  testWidgets('AutoSwapSettingsView mounts shared AutoSwapSettingsPage', (
    tester,
  ) async {
    final cubit = _MockAutoSwapSettingsCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state).thenReturn(const AutoSwapSettingsState());
    when(() => cubit.hasPendingSave).thenReturn(false);
    when(() => cubit.walletPickerCallback()).thenReturn((_) async {});

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: const [
          SwapLocalizations.delegate,
          bullUiLocalizationsDelegate,
        ],
        home: BlocProvider<AutoSwapSettingsCubit>.value(
          value: cubit,
          child: const AutoSwapSettingsView(),
        ),
      ),
    );

    expect(find.byType(AutoSwapSettingsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
