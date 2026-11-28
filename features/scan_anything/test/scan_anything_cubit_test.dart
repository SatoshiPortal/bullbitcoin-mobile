import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:scan_anything/src/domain/entities/explorer_page.dart';
import 'package:scan_anything/src/domain/entities/scanned_content.dart';
import 'package:scan_anything/src/domain/multipart_reader.dart';
import 'package:scan_anything/src/domain/scan_anything_failure.dart';
import 'package:scan_anything/src/domain/usecases/get_explorer_link_usecase.dart';
import 'package:scan_anything/src/domain/usecases/identify_scanned_content_usecase.dart';
import 'package:scan_anything/src/presentation/scan_anything_cubit.dart';

class _Identify extends Mock implements IdentifyScannedContentUsecase {}

class _Explorer extends Mock implements GetExplorerLinkUsecase {}

class _Multipart extends Mock implements MultipartReader {}

const _txid = TransactionIdContent(
  txid: 'txid',
  network: BitcoinNetwork.testnet,
);
const _page = ExplorerTransaction('txid', BitcoinNetwork.testnet);

void main() {
  late _Identify identify;
  late _Explorer explorer;
  late _Multipart multipart;
  late ScanAnythingCubit cubit;

  setUpAll(() => registerFallbackValue(_page));

  setUp(() {
    identify = _Identify();
    explorer = _Explorer();
    multipart = _Multipart();
    cubit = ScanAnythingCubit(
      identify: identify,
      explorerLink: explorer,
      multipart: multipart,
    );
  });

  tearDown(() => cubit.close());

  test('a scan shows the identified content', () async {
    when(() => identify.execute('txid'))
        .thenAnswer((_) async => const Ok(_txid));
    await cubit.onScanned('txid');
    expect(cubit.state, const ScanAnythingState.identified(content: _txid));
  });

  test('scans are ignored while a result is shown', () async {
    when(() => identify.execute(any()))
        .thenAnswer((_) async => const Ok(_txid));
    await cubit.onScanned('txid');
    await cubit.onScanned('other');
    verify(() => identify.execute(any())).called(1);
  });

  test('a recognized secret leaves no typed input behind', () async {
    when(() => identify.execute(any()))
        .thenAnswer((_) async => const Ok(RecoveryPhraseContent()));
    cubit.updateInput('twelve secret words');
    await cubit.identifyInput();
    cubit.reset();
    expect(cubit.state, const ScanAnythingState.input());
  });

  test('a failure keeps the input for correction', () async {
    when(() => identify.execute(any()))
        .thenAnswer((_) async => const Err(ScanAnythingUnrecognizedFailure()));
    cubit.updateInput('hello');
    await cubit.identifyInput();
    final state = cubit.state as ScanInput;
    expect(state.input, 'hello');
    expect(state.failure, isA<ScanAnythingUnrecognizedFailure>());
  });

  test('the parts of a multi-part code are counted, then identified', () async {
    when(() => multipart.add('B\$HT0200abcd'))
        .thenAnswer((_) async => const MultipartPartial(received: 1, total: 2));
    when(() => multipart.add('B\$HT0201abcd'))
        .thenAnswer((_) async => const MultipartComplete('joined'));
    when(() => identify.execute('joined'))
        .thenAnswer((_) async => const Ok(_txid));

    await cubit.onScanned('B\$HT0200abcd');
    expect((cubit.state as ScanInput).multipart?.received, 1);
    await cubit.onScanned('B\$HT0201abcd');
    expect(cubit.state, const ScanAnythingState.identified(content: _txid));
  });

  test('reset returns to the scanner', () async {
    when(() => identify.execute(any()))
        .thenAnswer((_) async => const Ok(_txid));
    await cubit.onScanned('txid');
    cubit.reset();
    expect(cubit.state, const ScanAnythingState.input());
    verify(() => multipart.reset()).called(greaterThan(0));
  });

  group('explorer pages', () {
    setUp(() async {
      when(() => identify.execute(any()))
          .thenAnswer((_) async => const Ok(_txid));
      await cubit.onScanned('txid');
    });

    test('are handed to the screen once, then cleared', () async {
      final link = Uri.parse('https://mempool.space/testnet/tx/txid');
      when(() => explorer.execute(_page)).thenAnswer((_) async => Ok(link));
      await cubit.openInExplorer(_page);
      expect((cubit.state as ScanIdentified).link, link);
      cubit.linkOpened();
      expect((cubit.state as ScanIdentified).link, isNull);
    });

    test('a failure is shown next to the content', () async {
      when(() => explorer.execute(any()))
          .thenAnswer((_) async => const Err(ScanAnythingExplorerFailure()));
      await cubit.openInExplorer(_page);
      final state = cubit.state as ScanIdentified;
      expect(state.content, _txid);
      expect(state.actionFailure, isA<ScanAnythingExplorerFailure>());
    });
  });
}
