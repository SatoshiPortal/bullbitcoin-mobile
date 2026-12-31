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

  const thresholdTx = (
    walletId: 'w1',
    txId: 'rounding-threshold',
    network: BitcoinNetwork.mainnet,
    feeSat: 106,
    vsize: 100,
  );

  Future<_SeededReplaceByFeeCubit> mountThreshold(WidgetTester tester) async {
    const fastest = FeeEntity(
      type: FeeType.fastest,
      feeRate: RelativeFee(1000),
    );
    final cubit =
        _SeededReplaceByFeeCubit(
          originalTransaction: thresholdTx,
          bumpFeeUsecase: _MockBumpFeeUsecase(),
        )..emit(
          const ReplaceByFeeState(fastestFeeRate: fastest, newFeeRate: fastest),
        );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: [
          bullUiLocalizationsDelegate,
          ...SendLocalizations.localizationsDelegates,
        ],
        home: BlocProvider<ReplaceByFeeCubit>.value(
          value: cubit,
          child: const ReplaceByFeeHomeView(tx: thresholdTx),
        ),
      ),
    );
    await tester.tap(find.text('CUSTOM FEE'));
    await tester.pumpAndSettle();
    return cubit;
  }

  for (final paste in [false, true]) {
    testWidgets('RBF accepts a ${paste ? 'pasted' : 'typed'} decimal comma', (
      tester,
    ) async {
      final cubit = await mountThreshold(tester);
      final editor = find.byType(EditableText);
      if (paste) {
        await tester.enterText(editor, '2,50');
      } else {
        await tester.enterText(editor, '');
        for (final text in ['2', '2,', '2,5', '2,50']) {
          tester.testTextInput.updateEditingValue(
            TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            ),
          );
          await tester.pump();
        }
      }
      await tester.pumpAndSettle();
      expect(cubit.state.customFeeBelowFloor, isFalse);
      expect(cubit.state.newFeeRate?.feeRate, const RelativeFee(625));
    });
  }

  testWidgets('RBF announces the first accepted two-decimal fee rate', (
    tester,
  ) async {
    final cubit = await mountThreshold(tester);
    final editor = find.byType(EditableText);
    await tester.enterText(editor, '2.06');
    await tester.pumpAndSettle();
    expect(cubit.state.customFeeBelowFloor, isTrue);
    expect(find.text('Minimum 2.07 sat/vB.'), findsOneWidget);

    await tester.enterText(editor, '2.07');
    await tester.pumpAndSettle();
    expect(cubit.state.customFeeBelowFloor, isFalse);
    expect(cubit.state.newFeeRate?.feeRate, const RelativeFee(518));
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
