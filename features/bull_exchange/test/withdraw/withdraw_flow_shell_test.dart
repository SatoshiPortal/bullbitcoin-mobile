import 'dart:convert';

import 'package:bull_exchange/bull_exchange.dart' show ExchangeLocalizations;
import 'package:bull_exchange/src/withdraw/presentation/withdraw_flow.dart';
import 'package:bull_exchange/src/withdraw/views/withdraw_amount_view.dart';
import 'package:bull_exchange/src/withdraw/views/withdraw_review_view.dart';
import 'package:bull_exchange/src/withdraw/withdraw_flow_shell.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullActionStack,
        BullAmountScope,
        BullAmountSnapshot,
        BullButton,
        BullThemeX;
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart' show bullUiLocalizationsDelegate;
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart';
import 'package:flutter/services.dart';
import 'package:bull_exchange/src/widgets/flow_busy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/button_finder.dart';

import 'package:material_ui/material_ui.dart';

import 'withdraw_fixtures.dart';

/// The review's brand image, served from memory (a 1x1 PNG).
final class _Assets extends CachingAssetBundle {
  static final _pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
  );

  @override
  Future<ByteData> load(String key) async => key == 'AssetManifest.bin'
      ? const StandardMessageCodec().encodeMessage(<String, Object>{})!
      : ByteData.sublistView(_pixel);
}

Future<ExchangeLocalizations> _pump(
  WidgetTester tester,
  WithdrawFlowState state, {
  List<WithdrawFlowEvent>? events,
  List<String>? opened,
  bool? hideAmounts,
}) async {
  final navigator = Navigator(
    pages: withdrawPagesFor(
      state,
      onEvent: (event) => events?.add(event),
      openOrder: (order) => opened?.add(order.orderId),
    ),
    onDidRemovePage: (_) {},
  );
  await tester.pumpWidget(
    DefaultAssetBundle(
      bundle: _Assets(),
      child: MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ...ExchangeLocalizations.localizationsDelegates,
          bullUiLocalizationsDelegate,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: hideAmounts == null
            ? navigator
            : BullAmountScope(
                snapshot: BullAmountSnapshot(
                  unit: .sats,
                  hideAmounts: hideAmounts,
                  isReady: true,
                ),
                writeUnit: (_) async => true,
                child: navigator,
              ),
      ),
    ),
  );
  await tester.pump();
  return ExchangeLocalizations.of(tester.element(find.byType(Navigator).last));
}

/// The review's primary action, named after the amount it withdraws.
Finder _confirm() => find
    .descendant(
      of: find.byType(BullActionStack),
      matching: find.byType(BullButton),
    )
    .first;

WithdrawConfirming _confirming(WithdrawConfirmState confirm) {
  final review = withdrawReviewState as WithdrawReview;
  return WithdrawConfirming(
    review.open,
    review.amount,
    review.recipient,
    review.order,
    confirm,
  );
}

void main() {
  testWidgets('hides the withdraw balance and balance choice from semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final labels = await _pump(tester, withdrawAmountState, hideAmounts: false);
    final caption = find.textContaining(labels.exchangeAmountOf('').trim());
    final choice = find.textContaining(labels.exchangeBalanceOf('CAD'));
    final balance = find.textContaining('100.00');
    final announced = find.bySemanticsLabel(RegExp(r'100\.00'));
    expect(caption, findsOneWidget);
    expect(choice, findsOneWidget);
    expect(balance, findsNWidgets(2));
    expect(announced, findsWidgets);

    await _pump(tester, withdrawAmountState, hideAmounts: true);
    expect(caption, findsOneWidget);
    expect(choice, findsOneWidget);
    expect(balance, findsNothing);
    expect(announced, findsNothing);
    await tester.tap(choice);
    await tester.pumpAndSettle();
    expect(balance, findsNothing);
    expect(announced, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final over = applyWithdraw(withdrawAmountState, const [
      WithdrawAmountChanged(AmountTyped('150')),
    ]);
    await _pump(tester, over, hideAmounts: true);
    expect(
      find.textContaining(labels.exchangeAmountOverBalance('').trim()),
      findsOneWidget,
    );
    expect(balance, findsNothing);
    expect(announced, findsNothing);
    semantics.dispose();
  });

  test('creating the order keeps the recipient step, held busy', () {
    final creating = applyWithdraw(withdrawRecipientState, [
      WithdrawRecipientPicked(withdrawBankRecipient),
    ]);
    expect(creating, isA<WithdrawOrdering>());
    final pages = withdrawPagesFor(
      creating,
      onEvent: (_) {},
      openOrder: (_) {},
    );
    expect(pages.last.key, const ValueKey('withdraw-recipient'));
    expect(switch (pages.last) {
      MaterialPage<void>(child: FlowBusy(:final busy)) => busy,
      _ => false,
    }, isTrue);
  });

  testWidgets('the amount page sends the typed text and Continue', (
    tester,
  ) async {
    final events = <WithdrawFlowEvent>[];
    final labels = await _pump(tester, withdrawAmountState, events: events);
    expect(find.byType(WithdrawAmountView), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '12');
    await tester.tap(buttonLabeled(labels.withdrawAmountContinue));
    expect(events.map((e) => (e as WithdrawAmountChanged).event), [
      isA<AmountTyped>().having((e) => e.text, 'text', '12'),
      isA<AmountContinuePressed>(),
    ]);
  });

  testWidgets('over the balance says so in red under Max and holds Continue', (
    tester,
  ) async {
    final events = <WithdrawFlowEvent>[];
    final over = applyWithdraw(withdrawAmountState, [
      const WithdrawAmountChanged(AmountTyped('150')),
    ]);
    final labels = await _pump(tester, over, events: events);
    final message = find.textContaining(
      labels.exchangeAmountOverBalance('').trim(),
    );
    final max = find.text(labels.buyMax.toUpperCase());
    expect(message, findsOneWidget);
    expect(max, findsOneWidget);
    expect(
      tester.getTopLeft(message).dy,
      greaterThan(tester.getTopLeft(max).dy),
    );
    await tester.tap(buttonLabeled(labels.withdrawAmountContinue));
    expect(events, isEmpty);
  });

  testWidgets('review offers Confirm; confirming shows no live Confirm', (
    tester,
  ) async {
    final events = <WithdrawFlowEvent>[];
    await _pump(tester, withdrawReviewState, events: events);
    expect(find.byType(WithdrawReviewView), findsOneWidget);
    await tester.tap(_confirm());
    expect(events.single, isA<WithdrawConfirmPressed>());

    events.clear();
    final review = withdrawReviewState as WithdrawReview;
    await _pump(
      tester,
      _confirming(ConfirmConfirming(review.target, 1)),
      events: events,
    );
    await tester.tap(_confirm());
    expect(events, isEmpty);
  });

  testWidgets('an unverified confirm offers Check again, never Confirm', (
    tester,
  ) async {
    final review = withdrawReviewState as WithdrawReview;
    final labels = await _pump(
      tester,
      _confirming(
        ConfirmUnverified(
          review.target,
          1,
          const ReadProblemUnreachable(isNetwork: true),
        ),
      ),
    );
    expect(
      tester
          .widget<BullActionStack>(find.byType(BullActionStack))
          .primary
          .label,
      labels.withdrawConfirmCheckAgainButton,
    );
  });

  testWidgets('verifying status renders as muted live text, not in error red', (
    tester,
  ) async {
    final review = withdrawReviewState as WithdrawReview;
    final labels = await _pump(
      tester,
      _confirming(ConfirmVerifying(review.target, 1)),
    );
    final statusFinder = find.text(labels.exchangeStepVerifying);
    expect(statusFinder, findsOneWidget);
    final text = tester.widget<Text>(statusFinder);
    final colors = tester.element(statusFinder).bull;
    expect(text.style?.color, colors.textMuted);
    expect(
      find.ancestor(
        of: statusFinder,
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('done opens the order', (tester) async {
    final opened = <String>[];
    final review = withdrawReviewState as WithdrawReview;
    final labels = await _pump(
      tester,
      WithdrawDone(review.open, withdrawOrder(status: OrderStatus.inProgress)),
      opened: opened,
    );
    await tester.tap(
      find.text(labels.withdrawSuccessOrderDetails.toUpperCase()),
    );
    expect(opened, ['w-1']);
  });

  testWidgets('a failed load shows why with a Retry', (tester) async {
    final events = <WithdrawFlowEvent>[];
    final labels = await _pump(
      tester,
      const WithdrawLoading(
        withdrawSession,
        ContextFailed(1, ReadProblemUnreachable(isNetwork: true)),
      ),
      events: events,
    );
    expect(find.text(labels.exchangeErrorNetwork), findsOneWidget);
    await tester.tap(buttonLabeled(labels.retry));
    expect(events.single, isA<WithdrawRetryPressed>());
  });

  // The flow's first pages sit alone in the flow's navigator, where nothing
  // can pop: each shows a back that is the flow's event.
  for (final (name, state) in [
    ('loading', withdrawFlowStart(withdrawSession).state),
    ('amount', withdrawAmountState),
    ('review', withdrawReviewState),
  ]) {
    testWidgets('the $name page has a back that sends WithdrawBackPressed', (
      tester,
    ) async {
      final events = <WithdrawFlowEvent>[];
      await _pump(tester, state, events: events);
      await tester.tap(find.byTooltip('Back'));
      expect(events.single, isA<WithdrawBackPressed>());
    });
  }
}
