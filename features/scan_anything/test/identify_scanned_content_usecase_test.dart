import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';
import 'package:satoshifier/payment_request.dart';
import 'package:scan_anything/src/domain/entities/explorer_page.dart';
import 'package:scan_anything/src/domain/entities/scan_action.dart';
import 'package:scan_anything/src/domain/entities/scanned_content.dart';
import 'package:scan_anything/src/domain/scan_anything_failure.dart';
import 'package:scan_anything/src/domain/usecases/identify_scanned_content_usecase.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:silent/silent.dart';

class _Environment implements ActiveEnvironmentReader {
  final Environment environment;

  const _Environment(this.environment);

  @override
  Future<Result<Environment, PreferencesFailure>>
  readActiveEnvironment() async => Ok(environment);
}

class _Inventory extends Mock implements WalletInventory {}

class _Silent extends Mock implements Silent {}

/// The action types offered, in order: what the user sees as the menu.
List<Type> _kinds(ScannedContent content) => [
  for (final action in content.actions) action.runtimeType,
];

void main() {
  late _Inventory inventory;
  late _Silent silent;
  late List<Network> swappable;
  final now = DateTime.utc(2026, 11, 28);

  setUpAll(() => registerFallbackValue(BitcoinNetwork.testnet));

  setUp(() {
    inventory = _Inventory();
    silent = _Silent();
    swappable = [];
    when(
      () => inventory.findWalletByPublicKey(
        any(),
        network: any(named: 'network'),
      ),
    ).thenAnswer((_) async => const Ok(null));
    when(() => silent.isFeatureEnabled())
        .thenAnswer((_) async => const Ok(true));
    when(() => silent.isSetUp()).thenAnswer((_) async => const Ok(true));
    when(() => silent.network())
        .thenAnswer((_) async => const Ok(BitcoinNetwork.testnet));
  });

  IdentifyScannedContentUsecase usecase({
    Environment environment = Environment.testnet,
    PaymentRequest? request,
    bool rawTransaction = false,
  }) => IdentifyScannedContentUsecase(
    environment: _Environment(environment),
    inventory: inventory,
    silent: silent,
    canSwapTo: (network) async => swappable.contains(network),
    isRawTransaction: (_) async => rawTransaction,
    parsePayment: (_, _) async =>
        request ?? (throw const FormatException('not a payment')),
    now: () => now,
  );

  Future<ScannedContent> identify(
    String text, {
    Environment environment = Environment.testnet,
    PaymentRequest? request,
    bool rawTransaction = false,
  }) async => switch (await usecase(
    environment: environment,
    request: request,
    rawTransaction: rawTransaction,
  ).execute(text)) {
    Ok(:final value) => value,
    Err(:final failure) => fail('unexpected $failure'),
  };

  test('empty input is a failure', () async {
    expect(
      await usecase().execute('  '),
      isA<Err<ScannedContent, ScanAnythingFailure>>(),
    );
  });

  test('a recovery phrase offers nothing and is never shown', () async {
    final content = await identify(
      'abandon abandon abandon abandon abandon abandon '
      'abandon abandon abandon abandon abandon about',
    );
    expect(content, isA<RecoveryPhraseContent>());
    expect(content.actions, isEmpty);
    expect(content.text, isNull);
  });

  test('a private key offers nothing', () async {
    final content = await identify(
      'cVt4o7BGAig1UXywgGSmARhxMdzP5qvQsxKkSsc1XEkw3tDTQFpy',
    );
    expect(content, isA<PrivateKeyContent>());
  });

  test('a txid opens on the explorer of the active network', () async {
    final content = await identify('A' * 64, environment: Environment.regtest);
    final explore = content.actions.first as OpenInExplorerAction;
    final page = explore.page as ExplorerTransaction;
    expect(page.txid, 'a' * 64);
    expect(page.network, BitcoinNetwork.regtest);
    expect(_kinds(content), [OpenInExplorerAction, CopyAction]);
  });

  test('a raw transaction goes to review and broadcast', () async {
    final content = await identify('ab' * 80, rawTransaction: true);
    expect(content, isA<SignedTransactionContent>());
    expect(
      (content.actions.first as ReviewAndBroadcastAction).payload,
      'ab' * 80,
    );
  });

  group('Electrum servers', () {
    test('are handed over as scanned', () async {
      final content = await identify('ssl://electrum.example.com:50002');
      final server = content as ElectrumServerContent;
      expect(server.address, 'electrum.example.com:50002');
      expect(server.useSsl, isTrue);
      expect(
        (content.actions.first as AddElectrumServerAction).server,
        'ssl://electrum.example.com:50002',
      );
      expect(
        (content.actions.last as CopyAction).text,
        'ssl://electrum.example.com:50002',
      );
    });

    test('read a bare host and port like the server settings do', () async {
      final content = await identify('electrum.example.com:50001:t');
      expect((content as ElectrumServerContent).useSsl, isFalse);
    });
  });

  test('unknown text is unrecognized', () async {
    final result = await usecase().execute('hello world');
    expect(
      (result as Err<ScannedContent, ScanAnythingFailure>).failure,
      isA<ScanAnythingUnrecognizedFailure>(),
    );
  });

  group('addresses', () {
    const testnetAddress = 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx';
    const bitcoin = PaymentRequest.bitcoin(
      address: testnetAddress,
      isTestnet: true,
    );

    test('can be sent to, explored and copied', () async {
      final content = await identify(testnetAddress, request: bitcoin);
      expect(_kinds(content), [SendAction, OpenInExplorerAction, CopyAction]);
      expect((content.actions.first as SendAction).request, testnetAddress);
    });

    test('offer a swap when Swap says it can be funded', () async {
      swappable = [BitcoinNetwork.testnet];
      final content = await identify(testnetAddress, request: bitcoin);
      final swap = content.actions.whereType<SwapToAddressAction>().single;
      expect(swap.address, testnetAddress);
      expect(swap.network, BitcoinNetwork.testnet);
    });

    test('a mainnet address on testnet is the wrong network', () async {
      final content = await identify(
        'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
        request: const PaymentRequest.bitcoin(
          address: 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4',
          isTestnet: false,
        ),
      );
      expect(content, isA<WrongNetworkContent>());
      expect(content.actions, isEmpty);
      expect((content as WrongNetworkContent).active, NetworkEnv.testnet);
    });

    test('a Liquid testnet address is wrong on regtest', () async {
      final content = await identify(
        'tlq1qexample',
        environment: Environment.regtest,
        request: const PaymentRequest.liquid(
          address: 'tlq1qexample',
          isTestnet: true,
        ),
      );
      expect(content, isA<WrongNetworkContent>());
    });

    test('a payment URI with only an address is a plain address', () async {
      final content = await identify(
        'bitcoin:$testnetAddress',
        request: const PaymentRequest.bip21(
          network: BitcoinNetwork.testnet,
          uri: 'bitcoin:$testnetAddress',
          address: testnetAddress,
        ),
      );
      expect(content, isA<BitcoinAddressContent>());
    });

    test('a payment URI with an amount is sent as a whole', () async {
      const uri = 'bitcoin:$testnetAddress?amount=0.001';
      final content = await identify(
        uri,
        request: const PaymentRequest.bip21(
          network: BitcoinNetwork.testnet,
          uri: uri,
          address: testnetAddress,
          amountSat: 100000,
        ),
      );
      expect((content as Bip21Content).amountSat, 100000);
      expect((content.actions.first as SendAction).request, uri);
    });
  });

  group('lightning invoices', () {
    PaymentRequest invoice(DateTime expiresAt) => PaymentRequest.bolt11(
      invoice: 'lntb1',
      amountSat: 1000,
      paymentHash: 'hash',
      expiresAt: expiresAt.millisecondsSinceEpoch ~/ 1000,
      isTestnet: true,
    );

    test('an open invoice can be paid', () async {
      final content = await identify(
        'lntb1',
        request: invoice(now.add(const Duration(hours: 1))),
      );
      expect(_kinds(content), [SendAction, CopyAction]);
    });

    test('an expired invoice can only be copied', () async {
      final content = await identify(
        'lntb1',
        request: invoice(now.subtract(const Duration(hours: 1))),
      );
      expect((content as LightningInvoiceContent).isExpired, isTrue);
      expect(_kinds(content), [CopyAction]);
    });

    test('a testnet invoice is fine on regtest too', () async {
      final content = await identify(
        'lntb1',
        environment: Environment.regtest,
        request: invoice(now.add(const Duration(hours: 1))),
      );
      expect(content, isA<LightningInvoiceContent>());
    });
  });

  group('silent payments', () {
    const address = 'tsp1qexample';

    setUp(() {
      when(() => silent.recognizeAddress(address)).thenAnswer(
        (_) async => const Ok(SilentAddressKind.silentPaymentTestnet),
      );
    });

    test('Silent checks the address before anything is offered', () async {
      when(() => silent.recognizeAddress('sp1qbroken'))
          .thenAnswer((_) async => const Err(SilentInvalidAddress('checksum')));
      final result = await usecase().execute('sp1qbroken');
      expect(
        (result as Err<ScannedContent, ScanAnythingFailure>).failure,
        isA<ScanAnythingUnrecognizedFailure>(),
      );
    });

    test('can be paid when the SP wallet runs on the network', () async {
      final content = await identify(address);
      final send = content.actions.first as SendAction;
      expect(send.silentPayment, isTrue);
      expect(_kinds(content), [SendAction, CopyAction]);
    });

    test('can only be copied before silent payments are set up', () async {
      when(() => silent.isSetUp()).thenAnswer((_) async => const Ok(false));
      final content = await identify(address);
      expect(_kinds(content), [CopyAction]);
    });

    test('a regtest SP address is wrong on testnet', () async {
      when(() => silent.recognizeAddress('sprt1qexample')).thenAnswer(
        (_) async => const Ok(SilentAddressKind.silentPaymentRegtest),
      );
      final content = await identify('sprt1qexample');
      expect(content, isA<WrongNetworkContent>());
    });
  });

  group('watch-only', () {
    const tpub =
        'tpubD6NzVbkrYhZ4XgiXtGrdW5XDAPFCL9h7we1vwNCpn8tGbBcgfVYjXyhWo4E1xkh56hjod1RhGjxbaTLV3X4FyWuejifB9jusQ46QzG87VKp';
    const descriptor = 'wpkh([73c5da0a/84h/1h/0h]$tpub/0/*)';

    test('a new key can be imported as parsed', () async {
      final content = await identify(tpub);
      final import = content.actions.first as ImportWatchOnlyAction;
      expect(import.input.pubkey, (content as WatchOnlyContent).input.pubkey);
      expect(_kinds(content), [ImportWatchOnlyAction, CopyAction]);
    });

    test('a key a wallet holds opens that wallet', () async {
      when(
        () => inventory.findWalletByPublicKey(
          descriptor,
          network: BitcoinNetwork.testnet,
        ),
      ).thenAnswer(
        (_) async => Ok(
          walletRegistrationForTesting(
            id: 'mine',
            network: BitcoinNetwork.testnet,
          ),
        ),
      );
      final content = await identify(descriptor);
      final open = content.actions.first as OpenWalletAction;
      expect(open.wallet.id, 'mine');
      expect(_kinds(content), [OpenWalletAction, CopyAction]);
    });

    test('the wallets of the active network are searched', () async {
      await identify(tpub, environment: Environment.regtest);
      verify(
        () => inventory.findWalletByPublicKey(
          tpub,
          network: BitcoinNetwork.regtest,
        ),
      ).called(1);
    });

    test('a testnet key on mainnet is the wrong network', () async {
      final content = await identify(tpub, environment: Environment.mainnet);
      expect(content, isA<WrongNetworkContent>());
      verifyNever(
        () => inventory.findWalletByPublicKey(
          any(),
          network: any(named: 'network'),
        ),
      );
    });

    test('a signer export is offered for its accounts', () async {
      final content = await identify('{"bip84":"$descriptor","bip44":"x"}');
      final export = (content as WalletExportContent).export;
      expect(export.scripts.map((script) => script.name), ['bip84', 'bip44']);
      expect(_kinds(content), [ImportWatchOnlyExportAction]);
    });
  });
}
