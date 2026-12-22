import 'dart:convert';

import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork, NetworkEnv;
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/swaps.dart' show SwapServerCredentials;
import 'package:test/test.dart';

import 'support/real_swap_backends.dart';

class _MockRowStore extends Mock implements SwapRowStore {}

String _blob(String boltzUrl) =>
    jsonEncode({'id': 'swap', 'out_amount': 50000, 'boltz_url': boltzUrl});

String? _address(String blob) =>
    (jsonDecode(blob) as Map<String, dynamic>)['boltz_url'] as String?;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const current = 'https://bull:new@boltz.example.com/v2';

  test('a swap marked as having sent its preimage keeps everything else', () {
    final marked = jsonDecode(
      blobWithPreimageSent(_blob('https://boltz.example.com/v2')),
    ) as Map<String, dynamic>;
    expect(marked, {
      'id': 'swap',
      'out_amount': 50000,
      'boltz_url': 'https://boltz.example.com/v2',
      'preimage_sent': true,
    });
  });

  test('reads the preimage-sent mark', () {
    expect(preimageSentIn('{"preimage_sent":true}'), isTrue);
    expect(preimageSentIn('{"preimage_sent":false}'), isFalse);
    expect(preimageSentIn('{"id":"swap"}'), isFalse);
    expect(preimageSentIn('not json'), isFalse);
    expect(preimageSentIn(null), isFalse);
  });

  test('a swap created without credentials uses the current ones', () {
    final blob = swapBlobOnServer(
      _blob('https://boltz.example.com/v2'),
      current: current,
    );

    expect(_address(blob), current);
    expect((jsonDecode(blob) as Map<String, dynamic>)['out_amount'], 50000);
  });

  test('a swap created with old credentials uses the current ones', () {
    expect(
      _address(
        swapBlobOnServer(
          _blob('https://bull:old@boltz.example.com/v2'),
          current: current,
        ),
      ),
      current,
    );
  });

  test('removed credentials are removed from the swap too', () {
    expect(
      _address(
        swapBlobOnServer(
          _blob('https://bull:old@boltz.example.com/v2'),
          current: 'https://boltz.example.com/v2',
        ),
      ),
      'https://boltz.example.com/v2',
    );
  });

  test('a swap on another server keeps its own address', () {
    for (final stored in [
      'https://other.example.com/v2',
      'https://bull:old@other.example.com/v2',
      'https://boltz.example.com:8443/v2',
      'http://boltz.example.com/v2',
      'https://boltz.example.com/api/v2',
    ]) {
      final blob = _blob(stored);
      expect(swapBlobOnServer(blob, current: current), blob);
    }
  });

  test('a blob that is not a swap is left as it is', () {
    for (final blob in ['not json', '[]', '{"id":"swap"}']) {
      expect(swapBlobOnServer(blob, current: current), blob);
    }
  });

  test('the engine points stored swaps at its own server', () async {
    final keychain = ReproKeychainBackend();
    keychain.values['swap_bitcoinMainnet_swap'] = _blob(
      'https://boltz.example.com/v2',
    );
    keychain.values['swap_bitcoinMainnet_other'] = _blob(
      'https://other.example.com/v2',
    );
    final storage = SwapStorage(
      rows: _MockRowStore(),
      secrets: keychain.capability,
    );
    final boltz = BoltzDatasource(
      environment: NetworkEnv.mainnet,
      url: 'boltz.example.com/v2',
      credentials: const SwapServerCredentials(
        username: 'bull',
        password: 'new',
      ),
      boltzStore: storage,
    );
    addTearDown(boltz.dispose);

    expect(
      _address(await boltz.readStoredSwapBlob(BitcoinNetwork.mainnet, 'swap')),
      current,
    );
    expect(
      _address(await boltz.readStoredSwapBlob(BitcoinNetwork.mainnet, 'other')),
      'https://other.example.com/v2',
    );
  });

  test('an abandoned engine never changes another engine\'s server', () async {
    final keychain = ReproKeychainBackend();
    keychain.values['swap_bitcoinMainnet_swap'] = _blob(
      'https://boltz.example.com/v2',
    );
    final storage = SwapStorage(
      rows: _MockRowStore(),
      secrets: keychain.capability,
    );
    // Two engines on one host with different credentials: swapping servers
    // reconfigures credentials without moving the swaps.
    const alpha = SwapServerCredentials(username: 'bull', password: 'alpha');
    const beta = SwapServerCredentials(username: 'bull', password: 'beta');
    final first = BoltzDatasource(
      environment: NetworkEnv.mainnet,
      url: 'boltz.example.com/v2',
      credentials: alpha,
      boltzStore: storage,
    );
    addTearDown(first.dispose);

    Future<String?> read(BoltzDatasource engine) async => _address(
      await engine.readStoredSwapBlob(BitcoinNetwork.mainnet, 'swap'),
    );

    expect(await read(first), 'https://bull:alpha@boltz.example.com/v2');

    // Each engine resolves the same stored swap to its own server, and a
    // build the switcher then abandons leaves the other engine untouched.
    final second = BoltzDatasource(
      environment: NetworkEnv.mainnet,
      url: 'boltz.example.com/v2',
      credentials: beta,
      boltzStore: storage,
    );
    expect(await read(second), 'https://bull:beta@boltz.example.com/v2');
    second.dispose();

    expect(
      await read(first),
      'https://bull:alpha@boltz.example.com/v2',
      reason: 'an abandoned engine must not retarget another engine\'s reads',
    );
  });
}
