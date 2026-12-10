import 'package:access/setup.dart';
import 'package:access/src/presentation/bloc/pin_code_setting_bloc.dart';
import 'package:access/src/ui/views/choose_pin_code_view.dart';
import 'package:access/src/ui/views/confirm_pin_code_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullPinDots, bullUiLocalizationsDelegate;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import '../../test_theme.dart';

class _MockPinCodeSettingBloc extends Mock implements PinCodeSettingBloc {}

void main() {
  Future<void> pumpPinScreen(
    WidgetTester tester, {
    required PinCodeSettingState state,
    required Widget screen,
  }) async {
    final bloc = _MockPinCodeSettingBloc();
    when(() => bloc.state).thenReturn(state);
    when(() => bloc.stream).thenAnswer((_) => const Stream.empty());

    await tester.pumpWidget(
      MaterialApp(
        theme: accessTestTheme(Brightness.light),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          AccessLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AccessLocalizations.supportedLocales,
        home: BlocProvider<PinCodeSettingBloc>.value(
          value: bloc,
          child: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('ChoosePinCodeView exposes an accessible name on the PIN field', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await pumpPinScreen(
        tester,
        state: const PinCodeSettingState(
          status: PinCodeSettingStatus.choose,
          choosePinKeyboardNumbers: [],
          confirmPinKeyboardNumbers: [],
        ),
        screen: const ChoosePinCodeView(),
      );

      expect(find.byType(BullPinDots), findsOneWidget);
      const title = 'Create new pin';
      final field = find.descendant(
        of: find.byType(BullPinDots),
        matching: find.bySemanticsLabel(title),
      );
      expect(field, findsOneWidget);
      expect(tester.getSemantics(field).label, title);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'ConfirmPinCodeView exposes an accessible name on the PIN field',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await pumpPinScreen(
          tester,
          state: const PinCodeSettingState(
            status: PinCodeSettingStatus.confirm,
            choosePinKeyboardNumbers: [],
            confirmPinKeyboardNumbers: [],
          ),
          screen: const ConfirmPinCodeView(),
        );

        expect(find.byType(BullPinDots), findsOneWidget);
        const title = 'Confirm new pin';
        final field = find.descendant(
          of: find.byType(BullPinDots),
          matching: find.bySemanticsLabel(title),
        );
        expect(field, findsOneWidget);
        expect(tester.getSemantics(field).label, title);
      } finally {
        semantics.dispose();
      }
    },
  );
}
