import 'dart:ui' show Tristate;

import 'package:ark_pages/ark_pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send_pages/send_pages.dart';

Widget _entry(
  WidgetTester tester, {
  Widget recipient = const SizedBox.shrink(),
  bool amount = true,
  bool hidden = false,
  int balance = 200000,
  ArkFiat? fiat,
  String input = '',
  ArkRequestFailure? failure,
  ValueChanged<String>? onAmount,
  VoidCallback? onContinue,
}) {
  final controller = TextEditingController(text: input);
  addTearDown(controller.dispose);
  return Builder(
    builder: (context) {
      final loc = arkLocalizationsOf(context);
      return SendPaymentPage(
        recipient: recipient,
        amount: (
          canonicalUnit: .sats,
          controller: controller,
          currencyCode: null,
          currencies: const [],
          isLiquid: false,
          fixedByRequest: false,
          issue: null,
          focusNode: null,
          onEntryChanged: (entry) {
            if (entry.isEdit) onAmount?.call(entry.sats?.toString() ?? '');
          },
          isMax: false,
          maxLoading: false,
          maxAmountSat: null,
        ),
        amountEquivalent: fiat?.text(context) ?? '',
        keepAmountVisibleWithKeyboard: true,
        externalIssue: failure == null
            ? null
            : (
                message: failure.text(context),
                concernsAmount: failure.concernsAmount,
              ),
        balanceSat: hidden ? null : balance,
        balanceText: hidden
            ? loc.hiddenAmount
            : loc.walletBalance(
                arkSatsMagnitude(context, BigInt.from(balance)),
              ),
        walletId: null,
        wallets: const [],
        fixedSource: (label: loc.arkTitle, network: loc.arkTitle),
        unit: .sats,
        onUnitChanged: (_) {},
        onWalletChanged: null,
        onBack: () {},
        onSettings: () {},
        onMax: null,
        maxDisabledHint: loc.arkMaxPaymentUnavailable,
        onContinue: onContinue ?? () {},
        recipientReady: amount,
        recipientAddress: amount ? 'ark-demo' : null,
        isBusy: false,
        showMax: true,
        showSettings: false,
      );
    },
  );
}

Future<void> mountArk(
  WidgetTester tester,
  Widget page, {
  Locale? locale,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      locale: locale,
      localizationsDelegates: const [
        ArkLocalizations.delegate,
        SendLocalizations.delegate,
        ...bullUiLocalizationsDelegates,
      ],
      supportedLocales: BullUiLocalizations.supportedLocales,
      home: page,
    ),
  );
}

const arkKeyboardViewport = Size(320, 480);

void expectArkAmountAboveAction(WidgetTester tester, String action) {
  final editor = find.byType(EditableText);
  final viewport = find.ancestor(
    of: editor,
    matching: find.byType(SingleChildScrollView),
  );
  expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isTrue);
  final field = tester.getRect(editor);
  final visible = tester.getRect(viewport);
  final button = tester.getRect(find.bySemanticsLabel(action));
  expect(field.top, greaterThanOrEqualTo(visible.top));
  expect(field.bottom, lessThanOrEqualTo(visible.bottom));
  expect(field.bottom, lessThan(button.top));
  expect(button.bottom, lessThanOrEqualTo(280));
  expect(tester.takeException(), isNull);
}

Future<void> pasteArkAmount(WidgetTester tester, String text) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.getData') return {'text': text};
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  final state = tester.state<EditableTextState>(find.byType(EditableText));
  final controller = state.widget.controller;
  controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: controller.text.length,
  );
  await state.pasteText(SelectionChangedCause.toolbar);
  await tester.pump();
}

const arkAmountLocales = [
  Locale('ar'),
  Locale('bn'),
  Locale.fromSubtags(languageCode: 'hi', scriptCode: 'Latn'),
];

String arkExpectedGrouping(Locale locale, int sats) {
  final separator = NumberFormat.decimalPattern(locale.toString())
      .symbols
      .GROUP_SEP;
  return sats.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => separator,
  );
}

void main() {
  testWidgets(
    'payment editing reports destination actions without any scanner service',
    (tester) async {
      var scans = 0;
      final edits = <String>[];
      final continuedWith = <String>[];
      await mountArk(
        tester,
        _entry(
          tester,
          amount: false,
          recipient: SendAddressInput(
            value: 'ark-demo',
            enabled: true,
            recognised: false,
            kind: .ark,
            error: null,
            amountSat: null,
            errorMessage: 'Check the address',
            onDraftChanged: edits.add,
            onInput: (_) {},
            onScan: () => scans++,
          ),
          onContinue: () => continuedWith.add(edits.last),
        ),
      );
      expect(find.text('Check the address'), findsOneWidget);
      expect(find.bySemanticsLabel('Scan'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Scan'));
      expect(scans, 1);
      await tester.enterText(find.byType(EditableText), 'another-address');
      await tester.enterText(find.byType(EditableText), 'another-addres');
      expect(edits, ['another-address', 'another-addres']);
      expect(find.bySemanticsLabel('Continue'), findsOneWidget);
      await tester.tap(find.text('CONTINUE'));
      expect(continuedWith, ['another-addres']);
    },
  );

  Widget amountPage(
    WidgetTester tester, {
    bool hidden = false,
    int balance = 200000,
    ArkFiat? fiat,
    String input = '',
    ArkRequestFailure? failure,
    ValueChanged<String>? onAmount,
  }) => _entry(
    tester,
    hidden: hidden,
    balance: balance,
    fiat: fiat,
    failure: failure,
    input: input,
    onAmount: onAmount,
  );

  testWidgets('pay forwards consecutive edits before the host rebuilds', (
    tester,
  ) async {
    final changes = <String>[];
    await mountArk(
      tester,
      amountPage(tester, input: '100', onAmount: changes.add),
    );
    await tester.showKeyboard(find.byType(EditableText));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '1000'),
    );
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '100'),
    );
    expect(changes, ['1000', '100']);
  });

  testWidgets(
    'the amount step uses hero amount, plain-text source, and pins Continue',
    (tester) async {
      await mountArk(
        tester,
        amountPage(tester, fiat: const ArkFiat(value: 25, currencyCode: 'USD')),
      );
      expect(find.byType(BullCopyField), findsNothing);
      expect(find.text('From · Ark'), findsOneWidget);
      expect(find.byType(BullDropdown<String>), findsNothing);
      expect(find.text('Ark'), findsOneWidget);
      final amount = tester.widget<BullAmountInput>(
        find.byType(BullAmountInput),
      );
      expect(amount.hero, isTrue);
      expect(find.text('AMOUNT'), findsNothing);
      expect(find.text('≈ 25.00 USD'), findsOneWidget);
      final semantics = tester.ensureSemantics();
      try {
        final max = find.bySemanticsLabel('MAX');
        expect(max, findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Tooltip &&
                widget.message == 'Max requires a current payment fee quote.',
          ),
          findsOneWidget,
        );
        final maxNode = tester.getSemantics(max).getSemanticsData();
        expect(maxNode.hint, 'Max requires a current payment fee quote.');
        expect(maxNode.flagsCollection.isEnabled, Tristate.isFalse);
      } finally {
        semantics.dispose();
      }
      final continueRect = tester.getRect(find.bySemanticsLabel('Next'));
      final viewportHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(
        continueRect.bottom,
        moreOrLessEquals(viewportHeight - BullSpacing.md, epsilon: 1),
      );
    },
  );

  testWidgets('the balance follows the privacy setting', (tester) async {
    await mountArk(tester, amountPage(tester, hidden: true));
    expect(find.textContaining('••••'), findsOneWidget);
    expect(find.textContaining('200,000'), findsNothing);
  });

  testWidgets(
    'the Ark Pay balance has a space while keeping separate text nodes',
    (tester) async {
      await mountArk(tester, amountPage(tester, balance: 150000));
      final balance = find.text('150,000 sats available');
      expect(balance, findsOneWidget);
      final row = find.ancestor(of: balance, matching: find.byType(Wrap)).first;
      final parts = tester
          .widgetList<RichText>(
            find.descendant(of: row, matching: find.byType(RichText)),
          )
          .map((text) => text.text.toPlainText())
          .toList();
      expect(parts, ['150,000 sats available', ' · ', 'MAX']);
      expect(parts.join(), '150,000 sats available · MAX');
    },
  );

  testWidgets('pay keeps the focused amount above Continue through rejection', (
    tester,
  ) async {
    await mountArk(
      tester,
      amountPage(tester, fiat: const ArkFiat(value: 25, currencyCode: 'USD')),
      size: arkKeyboardViewport,
    );
    await tester.showKeyboard(find.byType(EditableText));
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();
    expectArkAmountAboveAction(tester, 'Next');
    await mountArk(
      tester,
      amountPage(tester, failure: const ArkRequestFailed('Payment rejected')),
      size: arkKeyboardViewport,
    );
    await tester.pumpAndSettle();
    expect(find.text('Payment rejected'), findsOneWidget);
    expectArkAmountAboveAction(tester, 'Next');
  });

  for (final grouped in [false, true]) {
    testWidgets(
      grouped
          ? 'pay: a grouped paste is refused and keeps the previous amount'
          : 'pay accepts a pasted sats amount as raw digits',
      (tester) async {
        final changes = <String>[];
        await mountArk(tester, amountPage(tester, onAmount: changes.add));
        await tester.enterText(find.byType(EditableText), '42');
        await pasteArkAmount(tester, grouped ? '12,345' : '12345');
        expect(changes, grouped ? ['42'] : ['42', '12345']);
        expect(
          tester
              .widget<BullAmountInput>(find.byType(BullAmountInput))
              .amountController
              .text,
          grouped ? '42' : '12345',
        );
      },
    );
  }

  for (final locale in arkAmountLocales) {
    testWidgets('the balance keeps ASCII digits in $locale', (tester) async {
      await mountArk(
        tester,
        amountPage(tester, balance: 1234567),
        locale: locale,
      );
      expect(
        find.textContaining(arkExpectedGrouping(locale, 1234567)),
        findsOneWidget,
      );
    });
  }

  for (final (locale, text) in [
    (const Locale('en'), 'Check the destination and amount.'),
    (const Locale('fr'), 'Vérifiez la destination et le montant.'),
  ]) {
    testWidgets('a rejected request is worded by the page in $locale', (
      tester,
    ) async {
      await mountArk(
        tester,
        _entry(
          tester,
          amount: false,
          recipient: Builder(
            builder: (context) => SendAddressInput(
              value: 'ark-demo',
              enabled: true,
              recognised: false,
              kind: .ark,
              error: null,
              amountSat: null,
              errorMessage: const ArkRequestRejected().text(context),
              onInput: (_) {},
              onScan: () {},
            ),
          ),
        ),
        locale: locale,
      );
      expect(find.text(text), findsWidgets);
    });
  }
}
