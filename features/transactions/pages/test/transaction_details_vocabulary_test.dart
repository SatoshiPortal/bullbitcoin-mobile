import 'package:bull_ui/testing.dart' show testBullThemeData;
import 'package:bull_ui/bull_ui.dart';
import 'package:transactions_pages/transactions_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('en'),
  BullAmountSnapshot? amounts,
}) => tester.pumpWidget(
  MaterialApp(
    theme: testBullThemeData(Brightness.light),
    locale: locale,
    supportedLocales: TransactionsLocalizations.supportedLocales,
    localizationsDelegates: const [
      TransactionsLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
    ],
    home: Scaffold(
      body: amounts == null
          ? child
          : BullAmountScope(
              snapshot: amounts,
              writeUnit: (_) async => true,
              child: child,
            ),
    ),
  ),
);

Future<BuildContext> _context(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
}) async {
  late BuildContext context;
  await _pump(
    tester,
    Builder(
      builder: (c) {
        context = c;
        return const SizedBox.shrink();
      },
    ),
    locale: locale,
  );
  return context;
}

BullAmountSnapshot _snapshot({required bool hide}) => BullAmountSnapshot(
  unit: BitcoinUnit.sats,
  hideAmounts: hide,
  isReady: true,
);

void main() {
  testWidgets(
    'every label, title, action, notice and explanation is worded in every locale',
    (tester) async {
      for (final locale in TransactionsLocalizations.supportedLocales) {
        final context = await _context(tester, locale: locale);
        for (final kind in TransactionDetailsLabelKind.values) {
          expect(
            kind.resolve(context).trim(),
            isNotEmpty,
            reason: '$locale $kind',
          );
        }
        for (final kind in TransactionDetailsTitleKind.values) {
          expect(
            kind.resolve(context).trim(),
            isNotEmpty,
            reason: '$locale $kind',
          );
        }
        for (final kind in TransactionDetailsActionKind.values) {
          expect(
            kind.resolve(context).trim(),
            isNotEmpty,
            reason: '$locale $kind',
          );
        }
        for (final kind in TransactionDetailsNoticeKind.values) {
          expect(
            kind.resolve(context).trim(),
            isNotEmpty,
            reason: '$locale $kind',
          );
        }
        for (final kind in TransactionDetailsFeeExplanation.values) {
          expect(
            kind.resolve(context).trim(),
            isNotEmpty,
            reason: '$locale $kind',
          );
        }
        expect(
          const TransactionDetailsLabel.fromNamedWallet('Savings')
              .resolve(context),
          contains('Savings'),
          reason: '$locale',
        );
      }
    },
  );

  testWidgets('words are the ones the transactions catalogue carried', (
    tester,
  ) async {
    final en = await _context(tester);
    expect(
      TransactionDetailsLabelKind.transactionId.resolve(en),
      'Transaction ID',
    );
    expect(
      TransactionDetailsTitleKind.bitcoinPayment.resolve(en),
      'Bitcoin payment',
    );
    expect(TransactionDetailsActionKind.viewStatus.resolve(en), 'Status');
    expect(
      const TransactionDetailsLabel.fromNamedWallet('Savings').resolve(en),
      'From Savings',
    );
    final it = await _context(tester, locale: const Locale('it'));
    expect(
      TransactionDetailsLabelKind.transactionId.resolve(it),
      'ID transazione',
    );
    expect(TransactionDetailsActionKind.retry.resolve(it), 'Riprova');
  });

  testWidgets('wide labels are the long transaction id and wallet labels', (
    tester,
  ) async {
    expect(const TransactionDetailsLabel.kind(.liquidTxId).wide, isTrue);
    expect(const TransactionDetailsLabel.kind(.bitcoinTxId).wide, isTrue);
    expect(const TransactionDetailsLabel.kind(.amountSent).wide, isFalse);
    expect(
      const TransactionDetailsLabel.fromNamedWallet('Savings').wide,
      isTrue,
    );
    expect(const TransactionDetailsLabel.kind(.transactionId).wide, isFalse);
    expect(const TransactionDetailsLabel.text('Transfer ID').wide, isFalse);
  });

  group('amounts follow the privacy setting', () {
    testWidgets('visible sats carry their sign and unit', (tester) async {
      await _pump(
        tester,
        const TransactionDetailsRowsList(
          items: [
            TransactionDetailsAmountRow(
              label: TransactionDetailsLabel.kind(.totalDebit),
              amount: TransactionDetailsAmount.sats(
                250000,
                sign: BullAmountSign.debit,
              ),
            ),
            TransactionDetailsAmountRow(
              label: TransactionDetailsLabel.kind(.payinAmount),
              amount: TransactionDetailsAmount.currency(125, 'CAD'),
            ),
          ],
        ),
        amounts: _snapshot(hide: false),
      );
      expect(find.text('−250,000 SATS', findRichText: true), findsOneWidget);
      expect(find.text('125.00 CAD', findRichText: true), findsOneWidget);
    });

    testWidgets('hidden sats and currency amounts show no digits', (
      tester,
    ) async {
      await _pump(
        tester,
        const TransactionDetailsRowsList(
          items: [
            TransactionDetailsAmountRow(
              label: TransactionDetailsLabel.kind(.totalDebit),
              amount: TransactionDetailsAmount.sats(
                250000,
                sign: BullAmountSign.debit,
              ),
            ),
            TransactionDetailsAmountRow(
              label: TransactionDetailsLabel.kind(.payinAmount),
              amount: TransactionDetailsAmount.currency(125, 'CAD'),
            ),
          ],
        ),
        amounts: _snapshot(hide: true),
      );
      expect(find.textContaining('250'), findsNothing);
      expect(find.textContaining('125'), findsNothing);
      final loc = TransactionsLocalizations.of(
        tester.element(find.byType(TransactionDetailsRowsList)),
      );
      expect(find.text('${loc.amountHidden} sats'), findsOneWidget);
      expect(find.text('${loc.amountHidden} CAD'), findsOneWidget);
    });

    testWidgets('amounts stay hidden without a privacy snapshot', (
      tester,
    ) async {
      await _pump(
        tester,
        const TransactionDetailsRowsList(
          items: [
            TransactionDetailsAmountRow(
              label: TransactionDetailsLabel.kind(.totalDebit),
              amount: TransactionDetailsAmount.sats(250000),
            ),
          ],
        ),
      );
      expect(find.textContaining('250'), findsNothing);
    });
  });

  testWidgets('the date row words the date in the app language', (
    tester,
  ) async {
    final time = DateTime(2026, 12, 16, 9, 41);
    await _pump(
      tester,
      TransactionDetailsRowsList(
        items: [TransactionDetailsDateRow(time: time)],
      ),
    );
    expect(find.text('Date'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            RegExp(r'^Dec 16, 2026, 9:41\s?[AP]M$').hasMatch(w.data ?? ''),
      ),
      findsOneWidget,
    );
    await _pump(
      tester,
      TransactionDetailsRowsList(
        items: [TransactionDetailsDateRow(time: time)],
      ),
      locale: const Locale('it'),
    );
    expect(find.text('Data'), findsOneWidget);
    expect(find.textContaining('dic'), findsOneWidget);
  });

  group('the fee row with a provider rate and fiat values', () {
    TransactionDetailsRowsList rows({double? percent, bool fiat = true}) =>
        TransactionDetailsRowsList(
          items: [
            TransactionDetailsFeeRow(
              fees: [
                (
                  label: const TransactionDetailsLabel.kind(.lockupNetworkFee),
                  amount: TransactionDetailsAmount.sats(
                    100,
                    sign: BullAmountSign.debit,
                    fiat: fiat ? (magnitude: '0.10', code: 'CAD') : null,
                  ),
                ),
                (
                  label: TransactionDetailsLabel.transferFee(percent: percent),
                  amount: TransactionDetailsAmount.sats(
                    250,
                    sign: BullAmountSign.debit,
                    fiat: fiat ? (magnitude: '0.25', code: 'CAD') : null,
                  ),
                ),
              ],
              estimate: false,
              total: TransactionDetailsAmount.sats(
                350,
                sign: BullAmountSign.debit,
                fiat: fiat ? (magnitude: '0.35', code: 'CAD') : null,
              ),
              afterTotal: const [],
              explanation: TransactionDetailsFeeExplanation.payment,
            ),
          ],
        );

    testWidgets('names the rate and shows each fiat value', (tester) async {
      await _pump(tester, rows(percent: 0.25), amounts: _snapshot(hide: false));
      expect(find.text('0.35 CAD', findRichText: true), findsNothing);
      await tester.tap(find.text('−350 SATS', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('Swap fee (0.25%)'), findsOneWidget);
      expect(find.text('Swap fee'), findsNothing);
      expect(find.text('−250 SATS', findRichText: true), findsOneWidget);
      expect(find.text('0.25 CAD', findRichText: true), findsOneWidget);
      expect(find.text('0.10 CAD', findRichText: true), findsOneWidget);
      expect(find.text('0.35 CAD', findRichText: true), findsOneWidget);
    });

    testWidgets('formats the rate for the locale', (tester) async {
      await _pump(
        tester,
        rows(percent: 0.4),
        locale: const Locale('fr'),
        amounts: _snapshot(hide: false),
      );
      await tester.tap(find.textContaining('350'));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              RegExp(r"^Frais d'échange \(0,4\s?%\)$")
                  .hasMatch(widget.data ?? ''),
        ),
        findsOneWidget,
      );
    });

    testWidgets('stays in sats without a rate or a price', (tester) async {
      await _pump(tester, rows(fiat: false), amounts: _snapshot(hide: false));
      expect(find.textContaining('CAD', findRichText: true), findsNothing);
      await tester.tap(find.text('−350 SATS', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('Swap fee'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(find.text('−250 SATS', findRichText: true), findsOneWidget);
      expect(find.textContaining('CAD', findRichText: true), findsNothing);
    });

    testWidgets('hides the fiat values with the amounts', (tester) async {
      await _pump(tester, rows(percent: 0.25), amounts: _snapshot(hide: true));
      expect(find.textContaining('CAD', findRichText: true), findsNothing);
      await tester.tap(find.byType(BullTextLink));
      await tester.pumpAndSettle();
      expect(find.text('Swap fee (0.25%)'), findsOneWidget);
      expect(find.textContaining('CAD', findRichText: true), findsNothing);
      expect(find.textContaining('250', findRichText: true), findsNothing);
    });
  });

  testWidgets(
    'the fee row opens its sheet with worded lines and the estimate label',
    (tester) async {
      await _pump(
        tester,
        const TransactionDetailsRowsList(
          items: [
            TransactionDetailsFeeRow(
              fees: [
                (
                  label: TransactionDetailsLabel.kind(.networkFee),
                  amount: TransactionDetailsAmount.sats(
                    482,
                    sign: BullAmountSign.debit,
                  ),
                ),
              ],
              estimate: true,
              total: TransactionDetailsAmount.sats(
                482,
                sign: BullAmountSign.debit,
              ),
              afterTotal: [
                (
                  label: TransactionDetailsLabel.kind(.lockupAmount),
                  amount: TransactionDetailsAmount.sats(
                    250000,
                    sign: BullAmountSign.debit,
                  ),
                ),
              ],
              explanation: TransactionDetailsFeeExplanation.refund,
            ),
          ],
        ),
        amounts: _snapshot(hide: false),
      );
      expect(find.text('Fees'), findsOneWidget);
      await tester.tap(find.text('−482 SATS', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.text('Fee details'), findsOneWidget);
      expect(find.text('Network fee'), findsOneWidget);
      expect(find.text('Estimated total fees'), findsOneWidget);
      expect(find.text('Amount sent to swap'), findsOneWidget);
      expect(find.text('−250,000 SATS', findRichText: true), findsOneWidget);
      final context = tester.element(find.text('Fee details'));
      expect(
        find.text(TransactionDetailsFeeExplanation.refund.resolve(context)),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'an identifier row offers share and explorer only with their callbacks',
    (tester) async {
      const txid =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      Future<void> open({required bool actions}) async {
        await _pump(
          tester,
          TransactionDetailsRowsList(
            items: [
              TransactionDetailsIdentifierRow(
                label: const TransactionDetailsLabel.kind(.transactionId),
                value: txid,
                onShare: actions ? () {} : null,
                onExplorer: actions ? () {} : null,
              ),
            ],
          ),
        );
        await tester.tap(find.byType(BullTextLink));
        await tester.pumpAndSettle();
      }

      await open(actions: true);
      Finder word(String text) =>
          find.textContaining(RegExp('^\\s*$text\\s*\$', caseSensitive: false));
      expect(word('share'), findsOneWidget);
      expect(word('view in explorer'), findsOneWidget);
      expect(word('copy'), findsWidgets);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await open(actions: false);
      expect(word('share'), findsNothing);
      expect(word('view in explorer'), findsNothing);
    },
  );

  testWidgets('a notice joins its distinct non-empty messages', (tester) async {
    await _pump(
      tester,
      const TransactionDetailsNotice(
        messages: [
          TransactionDetailsNoticeText.kind(.broadcastWaiting),
          TransactionDetailsNoticeText.text(''),
          TransactionDetailsNoticeText.text('Waiting for the transaction'),
          TransactionDetailsNoticeText.text('Second'),
        ],
        tone: BullNoticeTone.warning,
      ),
    );
    expect(find.text('Waiting for the transaction\n\nSecond'), findsOneWidget);
  });
}
