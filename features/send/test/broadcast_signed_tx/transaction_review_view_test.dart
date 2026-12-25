import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:send_pages/send_pages.dart' show BroadcastTransactionReview;
import 'package:send/src/broadcast_signed_tx/presentation/transaction_review_cubit.dart';
import 'package:send/src/broadcast_signed_tx/presentation/transaction_review_state.dart';
import 'package:send/src/broadcast_signed_tx/transaction_review_view.dart';
import 'package:send/setup.dart' show SendLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

import 'reviewable_transaction_fixture.dart';

class _MockReviewCubit extends Mock implements TransactionReviewCubit {}

final _txid = 'a' * 64;
final _parent = 'b' * 64;

void main() {
  Future<SendLocalizations> pumpReview(
    WidgetTester tester, {
    required int inputSat,
    required int outputSat,
    BitcoinUnit unit = BitcoinUnit.sats,
    Future<bool> Function(BitcoinUnit)? writeUnit,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1600);
    addTearDown(tester.view.reset);
    final cubit = _MockReviewCubit();
    when(() => cubit.stream).thenAnswer((_) => const Stream.empty());
    when(() => cubit.state).thenReturn(
      TransactionReviewState.loaded(
        transaction: bitcoinReview(
          inputSat: inputSat,
          outputSat: outputSat,
          txid: _txid,
          parentTxid: _parent,
        ),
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
        home: Scaffold(
          body: SingleChildScrollView(
            child: BullAmountScope(
              snapshot: BullAmountSnapshot(
                unit: unit,
                hideAmounts: false,
                isReady: true,
              ),
              writeUnit: writeUnit ?? (_) async => true,
              child: BlocProvider<TransactionReviewCubit>.value(
                value: cubit,
                child: const TransactionReviewView(),
              ),
            ),
          ),
        ),
      ),
    );
    return SendLocalizations.delegate.load(const Locale('en'));
  }

  testWidgets('signed review uses preferred unit and requests its toggle', (
    tester,
  ) async {
    BitcoinUnit? requested;
    await pumpReview(
      tester,
      inputSat: 25000,
      outputSat: 24800,
      unit: BitcoinUnit.btc,
      writeUnit: (unit) async {
        requested = unit;
        return true;
      },
    );
    expect(find.text('0.000248'), findsOneWidget);
    final toggle = find.byTooltip('Show this amount in sats');
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(requested, BitcoinUnit.sats);
  });

  for (final id in [_txid, _parent]) {
    testWidgets('signed review opens identifier sheet for ${id[0]} txid', (
      tester,
    ) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.arguments case {'text': final String value}
              when call.method == 'Clipboard.setData') {
            copied = value;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final l10n = await pumpReview(tester, inputSat: 25000, outputSat: 24800);
      await tester.tap(find.text(bullShortIdentifier(id)));
      await tester.pumpAndSettle();
      final sheet = tester.widget<BullIdentifierSheet>(
        find.byType(BullIdentifierSheet),
      );
      expect(sheet.value, id);
      expect(sheet.splitTransactionId, isTrue);
      expect(sheet.onShare, isNotNull);
      expect(find.text(l10n.viewerViewInExplorer), findsNothing);
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is BullButton && widget.label == sheet.copyLabel,
        ),
      );
      expect(copied, id);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  }

  // Regression (Pixel 6a): a signed transaction edited to pay out more than
  // its inputs reviewed with an "Unknown" fee and no warning.
  testWidgets('warns when the outputs exceed the inputs', (tester) async {
    final l10n = await pumpReview(tester, inputSat: 25000, outputSat: 25300);

    expect(tester.takeException(), isNull);
    expect(find.text(l10n.coreScreensOutputsExceedInputs), findsOneWidget);
  });

  testWidgets('no warning for a transaction that pays a fee', (tester) async {
    final l10n = await pumpReview(tester, inputSat: 25000, outputSat: 24800);

    expect(tester.takeException(), isNull);
    expect(find.byType(BroadcastTransactionReview), findsOneWidget);
    expect(find.text(l10n.coreScreensOutputsExceedInputs), findsNothing);
  });

  testWidgets('detached signed transaction leaves its output total unsigned', (
    tester,
  ) async {
    final l10n = await pumpReview(tester, inputSat: 25000, outputSat: 24800);
    expect(find.text('24,800'), findsOneWidget);
    expect(find.text('−24,800'), findsNothing);
    expect(
      find.text(l10n.sendReviewTotalOutputs, findRichText: true),
      findsOneWidget,
    );
    expect(find.text(l10n.coreScreensChangeOutputUnknown), findsOneWidget);
    await tester.tap(find.text('−200 sats'));
    await tester.pumpAndSettle();
    expect(find.byType(BullFeeSheet), findsOneWidget);
  });
}
