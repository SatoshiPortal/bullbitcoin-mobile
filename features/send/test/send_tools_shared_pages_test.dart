import 'package:send_pages/send_pages.dart'
    show BroadcastSignedTxPage, ConsolidationPage, SendLocalizations;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:satoshifier/bbqr.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_cubit.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_state.dart';
import 'package:send/src/broadcast_signed_tx/presentation/views/broadcast_signed_tx_view.dart';
import 'package:send/src/consolidation/consolidation_view.dart';
import 'package:send/src/consolidation/presentation/consolidation_cubit.dart';
import 'package:send/src/consolidation/presentation/consolidation_state.dart';

class _ConsolidationCubit extends Mock implements ConsolidationCubit {}

class _BroadcastCubit extends Mock implements BroadcastSignedTxCubit {}

class _UnusedBbqr extends Fake implements Bbqr {}

void main() {
  Widget app(Widget home) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: [
      SendLocalizations.delegate,
      bullUiLocalizationsDelegate,
      ...SendLocalizations.localizationsDelegates,
    ],
    supportedLocales: SendLocalizations.supportedLocales,
    home: home,
  );

  testWidgets('consolidation View mounts the shared, actionable review', (
    tester,
  ) async {
    final cubit = _ConsolidationCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(
      () => cubit.state,
    ).thenReturn(const ConsolidationState(walletId: 'liquid', utxoCount: 15));
    when(() => cubit.canSubmit).thenReturn(true);
    when(() => cubit.consolidate()).thenAnswer((_) async {});
    await tester.pumpWidget(
      app(
        BlocProvider<ConsolidationCubit>.value(
          value: cubit,
          child: ConsolidationView(selectBalanceSat: (_, _) => 123000),
        ),
      ),
    );

    final page = tester.widget<ConsolidationPage>(
      find.byType(ConsolidationPage),
    );
    expect(page.review?.amountSat, 123000);
    expect(find.text('123,000 sats'), findsWidgets);
    final submit = find.widgetWithText(BullButton, 'Consolidate');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    verify(() => cubit.consolidate()).called(1);
  });

  testWidgets('broadcast View mounts the shared signed transaction input', (
    tester,
  ) async {
    final cubit = _BroadcastCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state)
        .thenReturn(BroadcastSignedTxState(bbqr: _UnusedBbqr()));
    when(() => cubit.tryParseTransaction(any())).thenAnswer((_) async {});
    await tester.pumpWidget(
      app(
        BlocProvider<BroadcastSignedTxCubit>.value(
          value: cubit,
          child: BroadcastSignedTxView(
            createReview: () => throw StateError('No transaction to review'),
            onDone: (_) {},
            successImage: BullBrandAssets.success,
          ),
        ),
      ),
    );

    expect(find.byType(BroadcastSignedTxPage), findsOneWidget);
    expect(find.text('PSBT or transaction hex'), findsOneWidget);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': 'sample'} : null,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.tap(find.byTooltip('Paste'));
    await tester.pump();
    verify(() => cubit.tryParseTransaction('sample')).called(1);
  });
}
