import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:fees/fees.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:send/setup.dart' show SendLocalizations;
import 'package:send/src/replace_by_fee/domain/fee_entity.dart';
import 'package:send/src/replace_by_fee/home_view.dart';
import 'package:send/src/replace_by_fee/presentation/cubit.dart';
import 'package:send/src/replace_by_fee/presentation/state.dart';

class _MockReplaceByFeeCubit extends Mock implements ReplaceByFeeCubit {}

void main() {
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
    expect(tester.takeException(), isNull);
  });
}
