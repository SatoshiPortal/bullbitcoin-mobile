import 'package:send_pages/send_pages.dart'
    show ReplaceByFeePage, SendLocalizations;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:fees/fees.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:send/src/replace_by_fee/domain/bump_fee_usecase.dart';
import 'package:send/src/replace_by_fee/domain/fee_entity.dart';
import 'package:send/src/replace_by_fee/domain/replace_by_fee_failure.dart';
import 'package:send/src/replace_by_fee/home_view.dart';
import 'package:send/src/replace_by_fee/presentation/cubit.dart';
import 'package:send/src/replace_by_fee/presentation/state.dart';

class _MockReplaceByFeeCubit extends Mock implements ReplaceByFeeCubit {}

class _MockBumpFeeUsecase extends Mock implements BumpFeeUsecase {}

class _SeededReplaceByFeeCubit extends ReplaceByFeeCubit {
  _SeededReplaceByFeeCubit({
    required super.originalTransaction,
    required super.bumpFeeUsecase,
  });

  @override
  Future<void> init() async {}
}

void main() {
  setUpAll(() {
    registerFallbackValue(const RelativeFee(250));
    registerFallbackValue(BitcoinNetwork.mainnet);
  });

  testWidgets('ReplaceByFeeHomeView mounts shared ReplaceByFeePage', (
    tester,
  ) async {
    final cubit = _MockReplaceByFeeCubit();
    final fastest = FeeEntity(
      type: FeeType.fastest,
      feeRate: NetworkFee.relativeFromSatPerVbyte(12),
    );
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state).thenReturn(
      ReplaceByFeeState(
        fastestFeeRate: fastest,
        newFeeRate: fastest,
        minRelay: NetworkFee.relativeFromSatPerVbyte(1),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: [
          SendLocalizations.delegate,
          bullUiLocalizationsDelegate,
          ...SendLocalizations.localizationsDelegates,
        ],
        supportedLocales: SendLocalizations.supportedLocales,
        home: BlocProvider<ReplaceByFeeCubit>.value(
          value: cubit,
          child: const ReplaceByFeeHomeView(
            tx: (
              walletId: 'w1',
              txId: 'tx1',
              network: BitcoinNetwork.mainnet,
              feeSat: 1000,
              vsize: 200,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(ReplaceByFeePage), findsOneWidget);
    expect(find.text('Fee Rate: 12.0 sat/vbyte'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'custom fee below the replacement floor keeps Broadcast disabled',
    (tester) async {
      final bump = _MockBumpFeeUsecase();
      when(
        () => bump.execute(
          walletId: any(named: 'walletId'),
          txid: any(named: 'txid'),
          newFeeRate: any(named: 'newFeeRate'),
          network: any(named: 'network'),
        ),
      ).thenAnswer((_) async => const Ok('replacement'));
      const tx = (
        walletId: 'w1',
        txId: 'tx1',
        network: BitcoinNetwork.mainnet,
        feeSat: 1000,
        vsize: 200,
      );
      final fastest = FeeEntity(
        type: FeeType.fastest,
        feeRate: NetworkFee.relativeFromSatPerVbyte(12),
      );
      final cubit =
          _SeededReplaceByFeeCubit(
            originalTransaction: tx,
            bumpFeeUsecase: bump,
          )..emit(
            ReplaceByFeeState(
              fastestFeeRate: fastest,
              newFeeRate: fastest,
              minRelay: NetworkFee.relativeFromSatPerVbyte(1),
            ),
          );
      addTearDown(cubit.close);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          localizationsDelegates: [
            SendLocalizations.delegate,
            bullUiLocalizationsDelegate,
            ...SendLocalizations.localizationsDelegates,
          ],
          supportedLocales: SendLocalizations.supportedLocales,
          home: BlocProvider<ReplaceByFeeCubit>.value(
            value: cubit,
            child: const ReplaceByFeeHomeView(tx: tx),
          ),
        ),
      );

      await tester.tap(find.text('CUSTOM FEE'));
      await tester.pumpAndSettle();
      // Valid custom input.
      await tester.enterText(find.byType(TextField), '15');
      await tester.pump();
      expect(cubit.state.customFeeBelowFloor, isFalse);

      // This clears minRelay (1 sat/vB), but cannot replace a 5 sat/vB fee.
      await tester.enterText(find.byType(TextField), '5.5');
      await tester.pump();
      expect(cubit.state.customFeeBelowFloor, isTrue);

      // Re-tapping the custom fee field must NOT clear the invalid flag.
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(cubit.state.customFeeBelowFloor, isTrue);

      final broadcast = find.byWidgetPredicate(
        (widget) => widget is BullButton && widget.label == 'Broadcast',
      );
      expect(tester.widget<BullButton>(broadcast).disabled, isTrue);
      await cubit.broadcast();

      expect(cubit.state.failure, isA<ReplaceByFeeFeeRateTooLowFailure>());
      verifyNever(
        () => bump.execute(
          walletId: any(named: 'walletId'),
          txid: any(named: 'txid'),
          newFeeRate: any(named: 'newFeeRate'),
          network: any(named: 'network'),
        ),
      );
    },
  );
}
