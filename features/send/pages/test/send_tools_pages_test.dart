import 'package:send_pages/send_pages.dart'
    show
        BroadcastScanNfcPage,
        BroadcastScanQrPage,
        BroadcastSignedTxIssue,
        BroadcastSignedTxPage,
        ConsolidationPage,
        ConsolidationPageStatus,
        ReplaceByFeePage,
        SendLocalizations;
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show BitcoinUnit;

Widget _wrapSendPage(Widget child) => wrapWithTheme(
  child,
  localizationsDelegates: const [SendLocalizations.delegate],
);

void main() {
  testWidgets(
    'broadcast retains the editor contents when an error rebuilds the page',
    (tester) async {
      final reported = <String>[];
      await tester.pumpWidget(
        _wrapSendPage(
          StatefulBuilder(
            builder: (context, setState) => BroadcastSignedTxPage(
              forSend: false,
              onBack: () {},
              onPaste: (value) => setState(() => reported.add(value)),
              onCamera: null,
              onNfc: null,
              onScanPushTx: null,
              onDone: () {},
              error: reported.isEmpty
                  ? null
                  : BroadcastSignedTxIssue.invalidTransaction,
            ),
          ),
        ),
      );
      final editor = find.byType(EditableText);
      final box = tester.getRect(find.byType(BullInputText));
      final label = tester.getRect(find.text('PSBT OR TRANSACTION HEX'));
      expect(box.contains(label.center), isTrue);
      expect(label.bottom, lessThan(tester.getRect(editor).top));
      await tester.enterText(editor, '70736274ff');
      await tester.pump();
      expect(
        tester
            .widget<BroadcastSignedTxPage>(find.byType(BroadcastSignedTxPage))
            .error,
        BroadcastSignedTxIssue.invalidTransaction,
      );
      expect(tester.widget<EditableText>(editor).controller.text, '70736274ff');
      await tester.enterText(editor, '70736274ffaa');
      await tester.pump();
      expect(
        tester.widget<EditableText>(editor).controller.text,
        '70736274ffaa',
      );
      expect(reported, ['70736274ff', '70736274ffaa']);
    },
  );

  for (final theme in Brightness.values) {
    testWidgets('broadcast input actions work in $theme', (tester) async {
      var cameras = 0;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(theme),
          localizationsDelegates: const [
            SendLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: BroadcastSignedTxPage(
            forSend: false,
            onBack: () {},
            onPaste: (_) {},
            onCamera: () => cameras++,
            onNfc: null,
            onScanPushTx: () {},
            onDone: () {},
          ),
        ),
      );
      expect(find.text('PSBT OR TRANSACTION HEX'), findsOneWidget);
      // One row of sources, in reading order, above the Broadcast action.
      final camera = tester.getCenter(find.text('CAMERA'));
      final nfc = tester.getCenter(find.text('NFC'));
      final pushTx = tester.getCenter(find.text('PUSHTX'));
      expect(camera.dy, nfc.dy);
      expect(nfc.dy, pushTx.dy);
      expect(camera.dx, lessThan(nfc.dx));
      expect(nfc.dx, lessThan(pushTx.dx));
      expect(
        nfc.dy,
        lessThan(
          tester.getCenter(find.widgetWithText(BullButton, 'BROADCAST')).dy,
        ),
      );
      // A phone-width screen shows every source label in full.
      for (final label in ['CAMERA', 'NFC', 'PUSHTX']) {
        final text = tester.renderObject<RenderParagraph>(find.text(label));
        expect(text.didExceedMaxLines, isFalse, reason: label);
      }
      await tester.tap(find.text('CAMERA'));
      expect(cameras, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('broadcast input fits large text in $theme', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(theme),
          localizationsDelegates: const [
            SendLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: BroadcastSignedTxPage(
              forSend: false,
              onBack: () {},
              onPaste: (_) {},
              onCamera: () {},
              onNfc: () {},
              onScanPushTx: () {},
              onDone: () {},
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a broadcast transaction ends on the Bitcoin send scene', (
    tester,
  ) async {
    var done = 0;
    await tester.pumpWidget(
      _wrapSendPage(
        BroadcastSignedTxPage(
          forSend: false,
          onBack: () {},
          onPaste: (_) {},
          onCamera: null,
          onNfc: null,
          onScanPushTx: null,
          onDone: () => done++,
          sent: true,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    final scene = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect(scene.network, BullPaymentNetwork.bitcoin);
    expect(scene.progress?.hasReachedSent, isTrue);
    expect(find.text('SENT'), findsOneWidget);
    expect(find.byType(BullSuccessIcon), findsNothing);
    await tester.tap(find.text('DONE'));
    expect(done, 1);
  });

  for (final theme in Brightness.values) {
    testWidgets('consolidation review order and large text in $theme', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: testBullThemeData(theme),
          localizationsDelegates: const [
            SendLocalizations.delegate,
            ...bullUiLocalizationsDelegates,
          ],
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: ConsolidationPage(
              status: ConsolidationPageStatus.review,
              review: const (
                amountSat: 612000,
                feeSat: 960,
                outputs: 48,
                transactions: 2,
              ),
              onBack: () {},
              onSubmit: () {},
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Consolidate'), findsWidgets);
      expect(find.text('Outputs'), findsOneWidget);
      expect(find.text('Network fees'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Outputs')).dy,
        lessThan(tester.getTopLeft(find.text('Network fees')).dy),
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('broadcast pins named input and review actions', (tester) async {
    final semantics = tester.ensureSemantics();
    var cameras = 0;
    Widget page({Widget? review, VoidCallback? broadcast}) =>
        BroadcastSignedTxPage(
          forSend: false,
          onBack: () {},
          onPaste: (_) {},
          onCamera: () => cameras++,
          onNfc: () {},
          onScanPushTx: () {},
          onDone: () {},
          review: review,
          onBroadcast: broadcast,
          error: review == null ? null : BroadcastSignedTxIssue.failed,
        );

    await tester.pumpWidget(_wrapSendPage(page()));
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Broadcast a signed transaction'),
      ),
      matchesSemantics(label: 'Broadcast a signed transaction', isHeader: true),
    );
    expect(
      find.text(
        'Paste or scan a signed PSBT or raw transaction from another device.',
      ),
      findsOneWidget,
    );
    // Off until a signed transaction has been pasted or scanned.
    _expectEnabled(tester, 'Broadcast', false);
    expect(find.bySemanticsLabel('Paste'), findsNothing);
    expect(find.byType(EditableText), findsOneWidget);
    expect(find.text('PSBT OR TRANSACTION HEX'), findsOneWidget);
    expect(find.bySemanticsLabel('PushTx'), findsOneWidget);
    expect(find.bySemanticsLabel('NFC'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Camera'));
    expect(cameras, 1);
    await _expectAccessible(tester);

    const review = Text('Transaction review');
    await tester.pumpWidget(_wrapSendPage(page(review: review)));
    expect(find.bySemanticsLabel('Camera'), findsNothing);
    expect(find.text('Transaction review'), findsOneWidget);
    expect(
      find.text(
        'We couldn\'t broadcast your transaction. Check your internet connection and try again.',
      ),
      findsOneWidget,
    );
    _expectEnabled(tester, 'Broadcast', false);
    await tester.pumpWidget(
      _wrapSendPage(page(review: review, broadcast: () {})),
    );
    _expectEnabled(tester, 'Broadcast', true);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('broadcast input matches standard height and grows downwards', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // Measure a plain BullInputText with a label in the same harness.
    await tester.pumpWidget(
      _wrapSendPage(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(BullSpacing.page),
            child: BullInputText(
              value: '',
              label: 'PSBT or transaction hex',
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    final standardHeight = tester.getSize(find.byType(BullInputText)).height;
    expect(standardHeight, moreOrLessEquals(BullSizes.input, epsilon: 0.5));

    // Empty BroadcastSignedTxPage input matches standardHeight (BullSizes.input).
    await tester.pumpWidget(
      _wrapSendPage(
        BroadcastSignedTxPage(
          forSend: false,
          onBack: () {},
          onPaste: (_) {},
          onCamera: () {},
          onNfc: () {},
          onScanPushTx: () {},
          onDone: () {},
        ),
      ),
    );
    final headingTopBefore = tester
        .getTopLeft(find.text('Broadcast a signed transaction'))
        .dy;
    final emptyHeight = tester.getSize(find.byType(BullInputText)).height;
    expect(emptyHeight, moreOrLessEquals(BullSizes.input, epsilon: 0.5));
    expect(emptyHeight, moreOrLessEquals(standardHeight, epsilon: 0.5));

    // Long pasted hex grows downwards up to 4 lines without moving the heading.
    final longHex = '02000000' * 40;
    await tester.enterText(find.byType(EditableText), longHex);
    await tester.pump();
    final headingTopAfter = tester
        .getTopLeft(find.text('Broadcast a signed transaction'))
        .dy;
    final grownHeight = tester.getSize(find.byType(BullInputText)).height;
    expect(headingTopAfter, moreOrLessEquals(headingTopBefore, epsilon: 0.5));
    expect(grownHeight, greaterThan(emptyHeight));

    // Even longer text is capped at the 4-line maximum height.
    await tester.enterText(find.byType(EditableText), '02000000' * 120);
    await tester.pump();
    final cappedHeight = tester.getSize(find.byType(BullInputText)).height;
    expect(cappedHeight, moreOrLessEquals(grownHeight, epsilon: 0.5));

    // 320x480 with a keyboard inset: no overflow.
    tester.view
      ..physicalSize = const Size(320, 480)
      ..viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('NFC scanner exposes its heading, scanner and back control', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var backs = 0;
    await tester.pumpWidget(
      _wrapSendPage(
        BroadcastScanNfcPage(
          onBack: () => backs++,
          scanner: const Center(child: Text('Waiting for an NFC tag')),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('NFC')),
      matchesSemantics(label: 'NFC', isHeader: true),
    );
    expect(find.text('Waiting for an NFC tag'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('QR scanner exposes a named close action and progress', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var closes = 0;
    await tester.pumpWidget(
      _wrapSendPage(
        BroadcastScanQrPage(
          scanner: const Center(child: Text('Camera preview')),
          onClose: () => closes++,
          progress: (received: 2, total: 5),
        ),
      ),
    );
    expect(find.text('Camera preview'), findsOneWidget);
    expect(find.text('2 / 5'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    expect(closes, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('consolidation preserves the default Intl number locale', (
    tester,
  ) async {
    final previous = Intl.defaultLocale;
    addTearDown(() => Intl.defaultLocale = previous);
    Intl.defaultLocale = 'en_US';
    await tester.pumpWidget(
      MaterialApp(
        theme: testBullThemeData(Brightness.light),
        locale: const Locale('fr'),
        supportedLocales: BullUiLocalizations.supportedLocales,
        localizationsDelegates: const [
          SendLocalizations.delegate,
          ...bullUiLocalizationsDelegates,
        ],
        home: ConsolidationPage(
          status: ConsolidationPageStatus.review,
          onBack: () {},
          review: const (
            amountSat: 612000,
            feeSat: 1960,
            outputs: 48,
            transactions: 2,
          ),
          onSubmit: null,
        ),
      ),
    );
    expect(
      find.ancestor(
        of: find.byType(BullAmountHero),
        matching: find.bySemanticsLabel('612,000 sats'),
      ),
      findsOneWidget,
    );
    expect(find.text('1,960 SATS', findRichText: true), findsOneWidget);
  });

  testWidgets('consolidation distinguishes review, progress and success', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var submits = 0;
    var backs = 0;
    Widget page(ConsolidationPageStatus status, {VoidCallback? submit}) =>
        ConsolidationPage(
          status: status,
          onBack: () => backs++,
          review: const (
            amountSat: 612000,
            feeSat: 960,
            outputs: 48,
            transactions: 2,
          ),
          onSubmit: submit,
        );

    await tester.pumpWidget(
      _wrapSendPage(page(ConsolidationPageStatus.review)),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('Outputs'), findsOneWidget);
    expect(find.text('48'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
    expect(find.text('960 SATS', findRichText: true), findsOneWidget);
    final submit = find.ancestor(
      of: find.text('CONSOLIDATE'),
      matching: find.byType(BullButton),
    );
    expect(tester.widget<BullButton>(submit).disabled, isTrue);

    await tester.pumpWidget(
      _wrapSendPage(
        page(ConsolidationPageStatus.review, submit: () => submits++),
      ),
    );
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    expect(submits, 1);
    await _expectAccessible(tester);

    await tester.pumpWidget(
      _wrapSendPage(page(ConsolidationPageStatus.broadcasting)),
    );
    expect(find.text('Consolidating…'), findsOneWidget);
    final busyAction = tester.widget<BullButton>(find.byType(BullButton));
    expect(busyAction.loading, isTrue);
    expect(busyAction.disabled, isTrue);
    expect(find.text('48'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
    expect(find.text('960 SATS', findRichText: true), findsOneWidget);
    expect(submits, 1);

    await tester.pumpWidget(
      _wrapSendPage(page(ConsolidationPageStatus.success)),
    );
    expect(find.text('Consolidation started'), findsOneWidget);
    expect(find.byType(BullSuccessIcon), findsOneWidget);
    expect(find.byType(BullButton), findsOneWidget);
    expect(find.text('Outputs'), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Done'));
    expect(backs, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets('consolidation keeps the fee dash and respects amount settings', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Widget page({required bool hidden, int? feeSat}) => BullAmountScope(
      snapshot: BullAmountSnapshot(
        unit: BitcoinUnit.btc,
        hideAmounts: hidden,
        isReady: true,
      ),
      writeUnit: (_) async => true,
      child: ConsolidationPage(
        status: ConsolidationPageStatus.review,
        review: (
          amountSat: 612000,
          feeSat: feeSat,
          outputs: 300,
          transactions: 2,
        ),
        onBack: () {},
        onSubmit: () {},
      ),
    );
    await tester.pumpWidget(_wrapSendPage(page(hidden: false)));
    expect(find.bySemanticsLabel('0.00612000 BTC'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    await tester.pumpWidget(_wrapSendPage(page(hidden: false, feeSat: 960)));
    expect(find.text('960 SATS', findRichText: true), findsOneWidget);
    await tester.pumpWidget(_wrapSendPage(page(hidden: true, feeSat: 960)));
    expect(find.text('**'), findsNWidgets(3));
    expect(find.textContaining('0.00612', findRichText: true), findsNothing);
    expect(find.textContaining('960 SATS', findRichText: true), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r'0\.00612|612,000 sats|960 sats')),
      findsNothing,
    );
    expect(find.text('300'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_forward), findsOneWidget);
    semantics.dispose();
  });

  for (final (state, fee) in [
    (ConsolidationPageStatus.review, 960),
    (ConsolidationPageStatus.review, null),
    (ConsolidationPageStatus.failed, null),
  ]) {
    testWidgets(
      'consolidation preserves the plain detail rows ($state, $fee)',
      (tester) async {
        await tester.pumpWidget(
          _wrapSendPage(
            ConsolidationPage(
              status: state,
              review: (
                amountSat: 612000,
                feeSat: fee,
                outputs: 300,
                transactions: 2,
              ),
              onBack: () {},
              onSubmit: () {},
            ),
          ),
        );
        final rows = find.byWidgetPredicate(
          (widget) => widget.runtimeType.toString() == '_InfoRow',
        );
        expect(rows, findsNWidgets(4));
        expect(find.byType(BullDetailsTable), findsNothing);
        final firstRow = tester.widget(rows.first);
        final column = find.ancestor(
          of: rows.first,
          matching: find.byWidgetPredicate(
            (widget) => widget is Column && widget.children.contains(firstRow),
          ),
        );
        expect(column, findsOneWidget);
        final items = tester.widget<Column>(column).children;
        expect(items, hasLength(7));
        for (final index in [1, 3, 5]) {
          expect((items[index] as Container).constraints?.maxHeight, 1);
        }
        for (final (i, label, vals) in [
          (0, 'Outputs', ['300', '2']),
          (1, 'Amount', ['612,000 SATS']),
          (2, 'Network fees', [fee == null ? '—' : '960 SATS']),
          (3, 'Transactions', ['2']),
        ]) {
          expect(tester.getTopLeft(rows.at(i)).dx, closeTo(24, 1));
          expect(
            find.descendant(of: rows.at(i), matching: find.text(label)),
            findsOneWidget,
          );
          for (final value in vals) {
            expect(
              find.descendant(
                of: rows.at(i),
                matching: find.text(value, findRichText: true),
              ),
              findsOneWidget,
            );
          }
        }
        expect(
          find.descendant(
            of: rows.first,
            matching: find.byIcon(Icons.arrow_forward),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('fee replacement exposes back and the selected fee option', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var backs = 0;
    var fastest = 0;
    Widget page({required bool selected, VoidCallback? broadcast}) =>
        ReplaceByFeePage(
          originalSatPerVbyte: 2.0,
          onBack: () => backs++,
          loading: false,
          options: (
            fastestSatPerVbyte: 8.5,
            fastestSelected: selected,
            onSelectFastest: () => fastest++,
            customFee: (
              initialValue: '3',
              minimumRate: '3.00',
              selected: !selected,
              focusNode: null,
              previewFor: (input) =>
                  (satPerVbyte: double.parse(input), warning: null),
              onChanged: (_) {},
            ),
          ),
          onBroadcast: broadcast,
        );

    await tester.pumpWidget(_wrapSendPage(page(selected: false)));
    expect(find.text('Replace-by-fee'), findsOneWidget);
    expect(find.text('Fee Rate: 2.0 sat/vbyte'), findsOneWidget);
    expect(find.byType(BullSegmented), findsOneWidget);
    expect(find.text('CUSTOM FEE'), findsOneWidget);
    final rate = tester.getRect(find.text('FEE RATE'));
    final field = tester.getRect(find.byType(BullInputText));
    expect(field.contains(rate.center), isTrue);
    expect(
      rate.bottom,
      lessThan(tester.getTopLeft(find.byType(EditableText)).dy),
    );
    _expectEnabled(tester, 'Broadcast', false);
    await tester.tap(find.text('FASTEST'));
    expect(fastest, 1);
    await tester.pumpWidget(
      _wrapSendPage(page(selected: true, broadcast: () {})),
    );
    _expectEnabled(tester, 'Broadcast', true);
    final segment = find.bySemanticsLabel(
      RegExp(r'^Fastest$', caseSensitive: false),
    );
    final semanticsData = tester.getSemantics(segment).getSemanticsData();
    expect(semanticsData.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(semanticsData.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('Fee Rate: 8.5 sat/vbyte'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    expect(backs, 1);
    await _expectAccessible(tester);
    semantics.dispose();
  });

  testWidgets(
    'consolidation pins primary action at viewport bottom when content overflows',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      var retries = 0;
      await tester.pumpWidget(
        _wrapSendPage(
          ConsolidationPage(
            status: ConsolidationPageStatus.failed,
            review: (
              amountSat: 500000,
              feeSat: 960,
              outputs: 48,
              transactions: 1,
            ),
            onBack: () {},
            onSubmit: () => retries++,
          ),
        ),
      );
      final submit = find.ancestor(
        of: find.text('CONSOLIDATE'),
        matching: find.byType(BullButton),
      );
      final loc = SendLocalizations.of(
        tester.element(find.byType(ConsolidationPage)),
      );
      final title = find.text(loc.consolidationScreenTitle);
      final paragraph = find.text(loc.consolidationScreenDescription);
      final notice = find.text(loc.consolidationFailedTitle);
      final amount = find.text('500,000');
      expect(
        tester.getSemantics(title),
        isSemantics(label: loc.consolidationScreenTitle, isHeader: true),
      );
      final left = tester.getTopLeft(title).dx;
      expect(tester.getTopLeft(paragraph).dx, closeTo(left, 1));
      expect(tester.getTopLeft(amount).dx, closeTo(left, 1));
      expect(
        tester.getTopLeft(notice).dy,
        greaterThan(tester.getTopLeft(paragraph).dy),
      );
      expect(
        tester.getTopLeft(amount).dy,
        greaterThan(tester.getTopLeft(notice).dy),
      );
      final beforeScroll = tester.getBottomLeft(submit).dy;
      expect(beforeScroll, closeTo(480 - BullSpacing.md, 2));
      expect(tester.getSize(submit).height, greaterThanOrEqualTo(48));
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -150),
      );
      await tester.pump();
      expect(tester.getBottomLeft(submit).dy, closeTo(beforeScroll, 1));
      expect(tester.takeException(), isNull);
      await tester.tap(submit);
      expect(retries, 1);
      semantics.dispose();
    },
  );

  testWidgets(
    'replace-by-fee pins primary action at viewport bottom when content overflows',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 420));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _wrapSendPage(
          ReplaceByFeePage(
            originalSatPerVbyte: 2.0,
            onBack: () {},
            loading: false,
            options: (
              fastestSatPerVbyte: 8.5,
              fastestSelected: false,
              onSelectFastest: () {},
              customFee: (
                initialValue: '3',
                minimumRate: '3.00',
                selected: true,
                focusNode: null,
                previewFor: (input) =>
                    (satPerVbyte: double.parse(input), warning: null),
                onChanged: (_) {},
              ),
            ),
            onBroadcast: () {},
          ),
        ),
      );
      final broadcast = find.byType(BullButton);
      final beforeScroll = tester.getBottomLeft(broadcast).dy;
      expect(beforeScroll, closeTo(420 - BullSpacing.md, 2));
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -150),
      );
      await tester.pump();
      expect(tester.getBottomLeft(broadcast).dy, closeTo(beforeScroll, 1));
    },
  );
}

void _expectEnabled(WidgetTester tester, String label, bool enabled) {
  expect(
    // The bar title can carry the same name as the action.
    tester.getSemantics(
      find.descendant(
        of: find.byType(BullButton),
        matching: find.bySemanticsLabel(label),
      ),
    ),
    matchesSemantics(
      label: label,
      isButton: true,
      hasEnabledState: true,
      isEnabled: enabled,
      hasTapAction: enabled,
    ),
  );
}

Future<void> _expectAccessible(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
}
