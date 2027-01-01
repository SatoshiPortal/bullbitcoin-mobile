import 'package:bull_ark/bull_ark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:send/src/payment/domain/usecases/find_ark_invoice_source_usecase.dart';

ArkAccountId arkInvoiceAccount(BitcoinNetwork network) => ArkAccountId(
  parent: Fingerprint('00112233'),
  network: network,
  serverIdentity: 'public-server',
);

ArkTransferFacade arkTransferFacade({
  BitcoinNetwork network = BitcoinNetwork.regtest,
  int spendable = 100000,
  bool isLightningDefault = false,
}) => ArkTransferFacade(
  () async => Ok(
    ArkTransferContext(
      config: ArkAccountConfig(
        id: arkInvoiceAccount(network),
        arkUrl: Uri.parse('https://ark.example'),
        primaryEsploraUrl: Uri.parse('https://chain.example'),
      ),
      snapshot: ArkSnapshot(
        account: arkInvoiceAccount(network),
        revision: 1,
        observedAt: DateTime.utc(2026),
        spendable: Sats.fromInt(spendable),
      ),
      boardSourceWalletId: 'bitcoin',
      isLightningDefault: isLightningDefault,
    ),
  ),
);

Bolt11PaymentRequest _invoice({int amount = 50000, bool isTestnet = true}) =>
    PaymentRequest.bolt11(
      invoice: 'lnbcrt1invoice',
      amountSat: amount,
      paymentHash: 'hash',
      expiresAt: 0,
      isTestnet: isTestnet,
    ) as Bolt11PaymentRequest;

void main() {
  test('offers Ark when its balance covers the invoice', () async {
    final source = await FindArkInvoiceSourceUsecase(
      arkTransferFacade(isLightningDefault: true),
    ).execute(_invoice());
    expect(source?.account, arkInvoiceAccount(BitcoinNetwork.regtest));
    expect(source?.invoice, 'lnbcrt1invoice');
    expect(source?.balanceSat, BigInt.from(100000));
    expect(source?.isLightningDefault, isTrue);
  });

  test('offers nothing Ark cannot pay', () async {
    final usecase = FindArkInvoiceSourceUsecase(arkTransferFacade());
    expect(await usecase.execute(_invoice(amount: 100001)), isNull);
    expect(await usecase.execute(_invoice(amount: 0)), isNull);
    expect(await usecase.execute(_invoice(isTestnet: false)), isNull);
  });

  test('offers nothing while Ark is off or cannot be read', () async {
    final failing = ArkTransferFacade(
      () async => const Err(ArkDisabledFailure()),
    );
    expect(
      await const FindArkInvoiceSourceUsecase(null).execute(_invoice()),
      isNull,
    );
    expect(
      await FindArkInvoiceSourceUsecase(failing).execute(_invoice()),
      isNull,
    );
  });
}
