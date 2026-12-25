import 'package:bull_ark/bull_ark.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:swap_feature/src/domain/entities/internal_transfer.dart';
import 'package:swap_feature/src/widgets/internal_transfer_form.dart';
import 'package:swap_pages/swap_pages.dart' show SwapLocalizations;

void main() {
  testWidgets(
    'internal transfer hides wallet balances in the form and picker',
    (tester) async {
      final account = ArkAccountId(
        parent: Fingerprint('00112233'),
        network: BitcoinNetwork.mainnet,
        serverIdentity: 'https://ark.example.invalid',
      );
      final ark = ArkTransferContext(
        config: ArkAccountConfig(
          id: account,
          arkUrl: Uri.parse('https://ark.example.invalid'),
          primaryEsploraUrl: Uri.parse('https://esplora.example.invalid'),
        ),
        snapshot: ArkSnapshot(
          account: account,
          revision: 1,
          observedAt: DateTime.utc(2026),
          stale: false,
          spendable: Sats.fromInt(234567),
        ),
        boardSourceWalletId: 'source',
      );
      final form = InternalTransferForm(
        wallets: [
          TransferWallet(
            id: 'source',
            label: 'Source wallet',
            kind: .bitcoin,
            network: .mainnet,
            balance: BigInt.from(123456),
            canSend: true,
          ),
        ],
        ark: ark,
        onContinue: (_) {},
        onExternal: () {},
      );

      Future<void> mount({required bool hidden}) => tester.pumpWidget(
        wrapWithTheme(
          BullAmountScope(
            snapshot: BullAmountSnapshot(
              unit: .sats,
              hideAmounts: hidden,
              isReady: true,
            ),
            writeUnit: (_) async => true,
            child: form,
          ),
          localizationsDelegates: const [SwapLocalizations.delegate],
        ),
      );

      await mount(hidden: false);
      expect(find.textContaining('123,456'), findsWidgets);
      expect(find.textContaining('234,567'), findsWidgets);

      await mount(hidden: true);
      expect(find.textContaining('123,456'), findsNothing);
      expect(find.textContaining('234,567'), findsNothing);
      expect(find.textContaining('**'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('transfer-from')));
      await tester.pumpAndSettle();
      expect(find.byType(BullPickerSheet<int>), findsOneWidget);
      expect(find.textContaining('123,456'), findsNothing);
      expect(find.textContaining('234,567'), findsNothing);
    },
  );
}
