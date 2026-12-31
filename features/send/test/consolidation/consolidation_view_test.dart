import 'dart:async';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:send_pages/send_pages.dart';
import 'package:send/src/consolidation/consolidation_view.dart';
import 'package:send/src/consolidation/domain/usecases/consolidate_liquid_wallet_usecase.dart';
import 'package:send/src/consolidation/presentation/consolidation_cubit.dart';
import 'package:send/src/consolidation/presentation/consolidation_state.dart';
import 'package:spend/testing.dart';

class _ConsolidationCubit extends Mock implements ConsolidationCubit {}

void main() {
  for (final locale in SendLocalizations.supportedLocales) {
    for (final theme in AppThemeType.values) {
      testWidgets('consolidation preserves its app copy in $locale $theme', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final copy = await SendLocalizations.delegate.load(locale);

        Future<void> pumpStatus(ConsolidationStatus status) async {
          final cubit = _ConsolidationCubit();
          when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
          when(() => cubit.canSubmit).thenReturn(true);
          when(() => cubit.state).thenReturn(
            ConsolidationState(
              walletId: 'liquid',
              status: status,
              utxoCount: 300,
              preview: ConsolidationPreview(
                SpendFixtures.consolidation(
                  transactionCount: 2,
                  totalFee: Sats.fromInt(960),
                ),
              ),
            ),
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData(theme),
              localizationsDelegates: [
                bullUiLocalizationsDelegate,
                ...SendLocalizations.localizationsDelegates,
              ],
              supportedLocales: SendLocalizations.supportedLocales,
              locale: locale,
              home: BlocProvider<ConsolidationCubit>.value(
                key: ValueKey(status),
                value: cubit,
                child: ConsolidationView(selectBalanceSat: (_, _) => 612000),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
        }

        await pumpStatus(ConsolidationStatus.idle);
        expect(find.text(copy.consolidationScreenTitle), findsWidgets);
        expect(find.text(copy.consolidationScreenDescription), findsOneWidget);
        expect(find.text(copy.consolidationRowNetworkFees), findsOneWidget);
        expect(find.text('960 SATS', findRichText: true), findsOneWidget);
        expect(find.text('612,000 SATS', findRichText: true), findsOneWidget);
        final rtl = {'ar', 'fa'}.contains(locale.languageCode);
        expect(
          Directionality.of(tester.element(find.byType(ConsolidationView))),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        await pumpStatus(ConsolidationStatus.failed);
        expect(find.text(copy.consolidationFailedTitle), findsOneWidget);
        expect(find.text(copy.consolidationFailedBody), findsOneWidget);
        await pumpStatus(ConsolidationStatus.broadcasting);
        expect(find.text(copy.consolidationInProgress), findsOneWidget);
        expect(find.text('960 SATS', findRichText: true), findsOneWidget);
        await pumpStatus(ConsolidationStatus.success);
        expect(find.text(copy.consolidationSuccessTitle), findsOneWidget);
        expect(find.text(copy.consolidationSuccessBody), findsOneWidget);
        expect(find.bySemanticsLabel(copy.consolidationDone), findsWidgets);
      });
    }
  }

  testWidgets('keeps the reviewed balance while the batch is broadcasting', (
    tester,
  ) async {
    final cubit = _ConsolidationCubit();
    final states = StreamController<ConsolidationState>.broadcast();
    addTearDown(states.close);
    const initial = ConsolidationState(walletId: 'liquid', utxoCount: 300);
    when(() => cubit.state).thenReturn(initial);
    when(() => cubit.stream).thenAnswer((_) => states.stream);
    when(() => cubit.canSubmit).thenReturn(true);
    var balance = 612000;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.dark),
        localizationsDelegates: const [
          SendLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: BlocProvider<ConsolidationCubit>.value(
          value: cubit,
          child: ConsolidationView(selectBalanceSat: (_, _) => balance),
        ),
      ),
    );
    expect(find.text('612,000 SATS', findRichText: true), findsOneWidget);
    expect(
      tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
      '612,000',
    );
    balance = 0;
    states.add(initial.copyWith(status: ConsolidationStatus.broadcasting));
    await tester.pump();
    expect(find.text('612,000 SATS', findRichText: true), findsOneWidget);
    expect(
      tester.widget<BullAmountHero>(find.byType(BullAmountHero)).amount,
      '612,000',
    );
    expect(find.bySemanticsLabel('0 sats'), findsNothing);
    expect(tester.widget<BullButton>(find.byType(BullButton)).loading, isTrue);
  });
}
