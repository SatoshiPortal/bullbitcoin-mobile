import 'package:flutter_test/flutter_test.dart';
import 'package:mempool/mempool.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:scan_anything/src/domain/entities/explorer_page.dart';
import 'package:scan_anything/src/domain/scan_anything_failure.dart';
import 'package:scan_anything/src/domain/usecases/get_explorer_link_usecase.dart';

class _Links extends Mock implements MempoolLinks {}

void main() {
  late _Links links;
  late GetExplorerLinkUsecase usecase;

  setUpAll(() => registerFallbackValue(BitcoinNetwork.testnet));

  setUp(() {
    links = _Links();
    usecase = GetExplorerLinkUsecase(links: links);
  });

  test('a transaction and an address open on their network', () async {
    final tx = Uri.parse('https://explorer.example/signet/tx/abc');
    final address = Uri.parse('https://explorer.example/address/tb1q');
    when(() => links.transaction('abc', network: BitcoinNetwork.signet))
        .thenAnswer((_) async => Ok(tx));
    when(() => links.address('tb1q', network: BitcoinNetwork.testnet))
        .thenAnswer((_) async => Ok(address));

    expect(
      await usecase.execute(
        const ExplorerTransaction('abc', BitcoinNetwork.signet),
      ),
      isA<Ok<Uri, ScanAnythingFailure>>().having((r) => r.value, 'value', tx),
    );
    expect(
      await usecase.execute(
        const ExplorerAddress('tb1q', BitcoinNetwork.testnet),
      ),
      isA<Ok<Uri, ScanAnythingFailure>>().having(
        (r) => r.value,
        'value',
        address,
      ),
    );
  });

  test('a server the links cannot be built for is a failure', () async {
    when(
      () => links.transaction(any(), network: any(named: 'network')),
    ).thenAnswer(
      (_) async =>
          const Err(MempoolUnsupportedNetworkFailure(BitcoinNetwork.testnet)),
    );

    final result = await usecase.execute(
      const ExplorerTransaction('abc', BitcoinNetwork.testnet),
    );

    expect(
      (result as Err<Uri, ScanAnythingFailure>).failure,
      isA<ScanAnythingExplorerFailure>(),
    );
  });
}
