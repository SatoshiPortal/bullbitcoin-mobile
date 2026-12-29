import 'package:receive_pages/receive_pages.dart'
    show
        ReceiveAdvancedSettingsTile,
        ReceiveAmountAction,
        ReceiveAmountLimitWarning,
        ReceiveAmountPage,
        ReceiveLocalizations,
        ReceiveNetworkMethod,
        ReceiveNetworkPage,
        ReceiveScaffoldPage;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Lightning entry shows bounds and creates an invoice', (
    tester,
  ) async {
    var created = 0;
    await _pumpAmount(tester, onContinue: () => created++);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Receive')),
      isSemantics(label: 'Receive', isHeader: true),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    // The prompt is a section heading above the amount.
    expect(
      tester.getSemantics(find.text('HOW MUCH DO YOU WANT TO RECEIVE?')),
      isSemantics(label: 'HOW MUCH DO YOU WANT TO RECEIVE?', isHeader: true),
    );
    expect(find.text('Arrives as L-BTC on Liquid.'), findsOneWidget);
    expect(find.bySemanticsLabel('Advanced settings'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(EditableText)).label,
      contains('Amount sats'),
    );
    final create = find.bySemanticsLabel('Create invoice');
    expect(
      tester.getSemantics(create),
      isSemantics(
        label: 'Create invoice',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await tester.tap(create);
    expect(created, 1);
  });

  testWidgets('Lightning amount disables creation outside the limits', (
    tester,
  ) async {
    await _pumpAmount(
      tester,
      sats: '50',
      limitWarning: ReceiveAmountLimitWarning.belowMinimum,
      failure: 'Could not prepare an invoice.',
    );
    expect(find.text('Enter at least 1,000 sats'), findsOneWidget);
    expect(find.text('Min 1,000 sats · Max 1,000,000 sats'), findsOneWidget);
    expect(find.text('Could not prepare an invoice.'), findsOneWidget);
    final create = find.bySemanticsLabel('Create invoice');
    expect(
      tester.getSemantics(create),
      isSemantics(label: 'Create invoice', isButton: true, isEnabled: false),
    );

    await _pumpAmount(tester, action: ReceiveAmountAction.creatingInvoice);
    expect(find.bySemanticsLabel('Create invoice'), findsNothing);
    final pending = find.bySemanticsLabel('Creating invoice…');
    expect(
      tester.getSemantics(pending),
      isSemantics(label: 'Creating invoice…', isButton: true, isEnabled: false),
    );
  });

  testWidgets('without options the amount stays in the middle', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          extensions: testBullExtensions,
          textTheme: testBullTypography.toTextTheme(),
        ),
        localizationsDelegates: const [
          ReceiveLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: ReceiveAmountPage(
          amountInput: const SizedBox(key: ValueKey('amount'), height: 60),
          action: ReceiveAmountAction.createInvoice,
          onContinue: () {},
        ),
      ),
    );
    final page = tester.getRect(find.byType(ReceiveAmountPage));
    final amount = tester.getCenter(find.byKey(const ValueKey('amount')));
    expect(amount.dy, closeTo(page.center.dy, page.height / 8));
  });
}

Future<void> _pumpAmount(
  WidgetTester tester, {
  String sats = '25000',
  ReceiveAmountAction action = ReceiveAmountAction.createInvoice,
  VoidCallback? onContinue,
  ReceiveAmountLimitWarning? limitWarning,
  String? failure,
}) async {
  final amount = TextEditingController(text: sats);
  addTearDown(amount.dispose);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      localizationsDelegates: const [
        ReceiveLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      home: ReceiveScaffoldPage(
        onBack: () {},
        loading: false,
        networkSelection: ReceiveNetworkPage(
          methods: const {
            ReceiveNetworkMethod.lightning,
            ReceiveNetworkMethod.liquid,
          },
          selected: ReceiveNetworkMethod.lightning,
          onSelected: (_) {},
        ),
        child: ReceiveAmountPage(
          amountInput: BullAmountInput(
            canonicalUnit: .sats,
            amountController: amount,
            hero: true,
          ),
          limits: (min: 1000, max: 1000000),
          limitWarning: limitWarning,
          arrivesAsLiquid: true,
          failure: failure,
          advancedSettings: ReceiveAdvancedSettingsTile(
            walletLabel: 'Instant Payments Wallet',
            link: false,
            onPressed: () {},
          ),
          action: action,
          onContinue: onContinue,
        ),
      ),
    ),
  );
  await tester.pump();
}
