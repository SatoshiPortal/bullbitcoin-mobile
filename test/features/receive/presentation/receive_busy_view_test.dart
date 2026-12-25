import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;
import 'package:bull_ui/bull_ui.dart'
    show BullQrCode, bullUiLocalizationsDelegate;
import 'package:bull_ui/app_theme.dart';
import 'package:receive/receive.dart';
import 'package:receive/testing.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _ReceiveBloc extends MockBloc<ReceiveEvent, ReceiveState>
    implements ReceiveBloc {}

void main() {
  for (final type in [ReceiveType.bitcoin, ReceiveType.liquid]) {
    testWidgets('$type unavailable address offers retry instead of empty QR', (
      tester,
    ) async {
      final bloc = _ReceiveBloc();
      when(() => bloc.state).thenReturn(
        ReceiveState(
          type: type,
          failure: const ReceiveAddressUnavailableFailure(),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: const [
            ReceiveLocalizations.delegate,
            bullUiLocalizationsDelegate,
            ...appLocalizationsDelegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<ReceiveBloc>.value(
            value: bloc,
            child: Builder(
              builder: (context) {
                Device.init(context);
                return const Scaffold(body: ReceiveQrContainer());
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(BullQrCode), findsNothing);
      await tester.tap(find.bySemanticsLabel('Retry'));
      verify(() => bloc.add(const ReceiveAddressRetried())).called(1);
    });
  }
}
