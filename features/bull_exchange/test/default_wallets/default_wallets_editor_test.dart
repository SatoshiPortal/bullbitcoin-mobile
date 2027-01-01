import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullUiLocalizations, bullUiLocalizationsDelegate;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

const _saved = 'tb1qa7jw5vxv0gak4tjwf6m4l9kmc34mr89usc2v2p';

void main() {
  late List<String> calls;

  Future<ExchangeLocalizations> pump(WidgetTester tester) async {
    calls = [];
    final exchange = exchangeForTesting(
      access: fixedAccessForTesting(
        const ExchangeAccessSignedIn(
          ExchangeSession(
            environment: ExchangeEnvironment.mainnet,
            epoch: 1,
            sessionId: 's',
          ),
        ),
      ),
      getDefaultWallets: () async => const Ok(
        DefaultWallets(
          bitcoin: DefaultWallet(
            recipientId: 'r-btc',
            walletType: BtcNetwork.bitcoin,
            address: _saved,
          ),
        ),
      ),
      saveDefaultWallet:
          ({required walletType, required address, existingRecipientId}) async {
            calls.add('save ${walletType.name} $address');
            return WriteDone(
              DefaultWallet(
                recipientId: 'r-new',
                walletType: walletType,
                address: address,
              ),
            );
          },
      deleteDefaultWallet:
          ({
            required recipientId,
            required walletType,
            required address,
          }) async {
            calls.add('delete ${walletType.name}');
            return const WriteDone(null);
          },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          bullUiLocalizationsDelegate,
          ...ExchangeLocalizations.localizationsDelegates,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: Scaffold(
          body: DefaultWalletsEditor(
            exchange: exchange,
            payoutFields: (
              validate: (_, raw) async => raw,
              buildField:
                  ({
                    required type,
                    required value,
                    required label,
                    required hint,
                    required enabled,
                    required onChanged,
                    required onValidationChanged,
                  }) => TextField(
                    key: const Key('address'),
                    enabled: enabled,
                    onChanged: (text) {
                      onChanged(text);
                      onValidationChanged(text.isNotEmpty);
                    },
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ExchangeLocalizations.of(tester.element(find.byType(Scaffold)));
  }

  BullUiLocalizations kitLoc(WidgetTester tester) =>
      BullUiLocalizations.of(tester.element(find.byType(Scaffold)));

  testWidgets('the list shows each rail, its address or Add', (tester) async {
    final loc = await pump(tester);
    expect(
      find.text(loc.exchangeBitcoinWalletsBitcoinAddressLabel),
      findsOneWidget,
    );
    expect(
      find.text(loc.exchangeBitcoinWalletsLiquidAddressLabel),
      findsOneWidget,
    );
    expect(find.text('tb1qa7jw…usc2v2p'), findsOneWidget);
    expect(
      find.text(kitLoc(tester).exchangeDefaultWalletNotSet),
      findsNWidgets(2),
    );
    expect(
      find.text(kitLoc(tester).exchangeDefaultWalletAdd),
      findsNWidgets(2),
    );
  });

  testWidgets('Add opens the rail, saves, and returns to the list', (
    tester,
  ) async {
    final loc = await pump(tester);
    await tester.tap(find.text(kitLoc(tester).exchangeDefaultWalletAdd).last);
    await tester.pumpAndSettle();
    final title = loc.exchangeBitcoinWalletsLiquidAddressLabel.toUpperCase();
    expect(find.text(title), findsOneWidget);
    expect(find.text(loc.exchangeDefaultWalletDelete), findsNothing);

    await tester.enterText(find.byKey(const Key('address')), 'lq1demo');
    await tester.pump();
    await tester.tap(find.text(loc.save.toUpperCase()));
    await tester.pumpAndSettle();

    expect(calls, ['save liquid lq1demo']);
    expect(find.text(title), findsNothing);
    // The saved notice's snackbar runs out.
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a saved address can be deleted from its editor', (tester) async {
    final loc = await pump(tester);
    await tester.tap(find.text(loc.exchangeBitcoinWalletsBitcoinAddressLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(loc.exchangeDefaultWalletDelete));
    await tester.pumpAndSettle();

    expect(calls, ['delete bitcoin']);
    expect(
      find.text(loc.exchangeBitcoinWalletsBitcoinAddressLabel.toUpperCase()),
      findsNothing,
    );
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Cancel leaves the editor without saving', (tester) async {
    final loc = await pump(tester);
    await tester.tap(find.text(loc.exchangeBitcoinWalletsBitcoinAddressLabel));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('address')), 'bc1qother');
    await tester.pump();
    await tester.tap(find.text(loc.cancel.toUpperCase()));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(find.text('tb1qa7jw…usc2v2p'), findsOneWidget);
  });
}
