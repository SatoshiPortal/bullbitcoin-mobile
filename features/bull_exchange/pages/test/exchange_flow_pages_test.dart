import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeLimitTargetPage,
        ExchangeLocalizations,
        ExchangeOrderAmountInput,
        ExchangePayRecipientsPage,
        ExchangeRecipientDetailsContent,
        ExchangeRecipientResults,
        ExchangeRecipientTile,
        ExchangeSecureFileUploadPage,
        ExchangeSupportChatDraft,
        ExchangeUploadStatus;
import 'package:exchange_pages/src/exchange_fund_detail.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> mount(WidgetTester tester, Widget page) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: const [
        ExchangeLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      home: page,
    ),
  );

  testWidgets('limit target keeps text editing in the visual page', (
    tester,
  ) async {
    String? typed;
    double? discount;
    await mount(
      tester,
      ExchangeLimitTargetPage<String>(
        currencyCode: 'CAD',
        currency: 'CAD',
        price: 90_000,
        indexPrice: 100_000,
        discount: 10,
        choices: const [(value: 'CAD', label: 'CAD')],
        onBack: () {},
        onPriceTyped: (value) => typed = value,
        onDiscountChanged: (value) => discount = value,
      ),
    );
    final context = tester.element(
      find.byType(ExchangeLimitTargetPage<String>),
    );
    final loc = ExchangeLocalizations.of(context);
    await tester.enterText(find.byType(EditableText), '89500');
    expect(typed, '89500');
    await tester.tap(find.byTooltip(loc.limitOrdersDiscountMore));
    expect(discount, 10.5);
  });

  testWidgets('limit target segments two fixed balance choices', (
    tester,
  ) async {
    String? currency;
    await mount(
      tester,
      ExchangeLimitTargetPage<String>(
        currencyCode: 'CAD',
        currency: 'CAD',
        price: 90_000,
        indexPrice: 100_000,
        discount: 10,
        choices: const [
          (value: 'CAD', label: 'CAD balance'),
          (value: 'USD', label: 'USD balance'),
        ],
        onCurrencyChanged: (value) => currency = value,
        onBack: () {},
      ),
    );
    expect(find.byType(BullSegmented), findsOneWidget);
    expect(find.byType(BullDropdown<String>), findsNothing);
    await tester.tap(find.text('USD BALANCE'));
    expect(currency, 'USD');
  });

  testWidgets('support chat draft has an accessible name and full height', (
    tester,
  ) async {
    await mount(
      tester,
      Scaffold(body: ExchangeSupportChatDraft(onChanged: (_) {})),
    );
    final context = tester.element(find.byType(ExchangeSupportChatDraft));
    final loc = ExchangeLocalizations.of(context);
    expect(find.bySemanticsLabel(loc.exchangeSupportChatInputHint), findsOne);
    expect(
      tester.getSize(find.byType(BullInputText)).height,
      greaterThanOrEqualTo(64),
    );
  });

  testWidgets('synthetic amount stays read-only without a draft owner', (
    tester,
  ) async {
    await mount(
      tester,
      const Scaffold(
        body: ExchangeOrderAmountInput(
          code: 'CAD',
          decimals: 2,
          draftText: '42',
        ),
      ),
    );
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.readOnly, isTrue);
    expect(field.controller.text, '42');
  });

  testWidgets(
    'a rejected edit resyncs to an unchanged draft and clamps caret',
    (tester) async {
      final edits = <String>[];
      Widget amount() => Scaffold(
        body: ExchangeOrderAmountInput(
          code: 'CAD',
          decimals: 2,
          draftText: '42',
          onTyped: edits.add,
        ),
      );
      await mount(tester, amount());
      final field = find.byType(EditableText);
      await tester.enterText(field, '1234');
      expect(edits, ['1234']);

      await mount(tester, amount());
      final controller = tester.widget<EditableText>(field).controller;
      expect(controller.text, '42');
      expect(controller.selection, const TextSelection.collapsed(offset: 2));
      expect(edits, ['1234']);
    },
  );

  testWidgets('recipient body selects and its labeled action opens details', (
    tester,
  ) async {
    final events = <String>[];
    await mount(
      tester,
      ExchangePayRecipientsPage(
        onBack: () {},
        content: ExchangeRecipientResults(
          count: 1,
          itemBuilder: (context, _) => ExchangeRecipientTile(
            flag: '🇨🇦',
            name: 'Demo recipient',
            details: '•••• 0042',
            onTap: () => events.add('selected'),
            onDetails: () => events.add('details'),
          ),
        ),
      ),
    );
    final context = tester.element(find.byType(ExchangeRecipientTile));
    final loc = ExchangeLocalizations.of(context);
    await tester.tap(find.text('Demo recipient'));
    await tester.tap(find.bySemanticsLabel(loc.recipientsShowDetails));
    expect(events, ['selected', 'details']);
  });

  testWidgets('the recipients back arrow sits where every page has it', (
    tester,
  ) async {
    await mount(
      tester,
      BullPageShell(
        title: 'Get paid in',
        onBack: () {},
        body: const SizedBox(),
      ),
    );
    final standard = tester.getTopLeft(find.byType(BullTopBar));
    final standardBack = tester.getCenter(find.byTooltip('Back'));
    await mount(
      tester,
      ExchangePayRecipientsPage(
        onBack: () {},
        filter: BullFilterButton(active: false, onPressed: () {}),
        content: const SizedBox(),
      ),
    );
    // The top bar is not padded twice: the arrow lines up across pages.
    expect(tester.getTopLeft(find.byType(BullTopBar)), standard);
    expect(tester.getCenter(find.byTooltip('Back')), standardBack);
  });

  testWidgets('recipient account details are red text that copies, no icon', (
    tester,
  ) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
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
    await mount(
      tester,
      Scaffold(
        body: ExchangeRecipientDetailsContent(
          name: 'Demo recipient',
          method: 'Interac e-Transfer',
          accountFields: const [
            (label: 'Email', value: 'demo.recipient@example.com'),
          ],
          country: 'Canada',
          onUse: () {},
        ),
      ),
    );
    expect(find.byIcon(BullIcons.contentCopy), findsNothing);
    expect(
      tester.widget<BullCopyValue>(find.byType(BullCopyValue)).value,
      'demo.recipient@example.com',
    );
    await tester.longPress(find.byType(BullCopyValue));
    await tester.pump();
    expect(copied, ['demo.recipient@example.com']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a bank detail copies from the value, no icon', (tester) async {
    final copied = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text']);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await mount(
      tester,
      const Scaffold(
        body: FundExchangeDetail(label: 'IBAN', value: 'FR7616958', number: 1),
      ),
    );
    expect(find.byIcon(BullIcons.contentCopy), findsNothing);
    await tester.longPress(find.bySemanticsLabel('IBAN, FR7616958'));
    await tester.pump();
    await tester.pump();
    expect(copied, ['FR7616958']);
    expect(find.text('Copied to clipboard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('rejected upload offers a labeled reupload action', (
    tester,
  ) async {
    var taps = 0;
    await mount(
      tester,
      ExchangeSecureFileUploadPage(
        status: ExchangeUploadStatus.rejected,
        onBack: () {},
        onUpload: () => taps++,
      ),
    );
    final context = tester.element(find.byType(ExchangeSecureFileUploadPage));
    final loc = ExchangeLocalizations.of(context);
    expect(
      find.text(loc.exchangeFileUploadStatusRejectedBadge),
      findsOneWidget,
    );
    await tester.tap(
      find.bySemanticsLabel(loc.exchangeFileUploadTapToReupload),
    );
    expect(taps, 1);
  });
}
