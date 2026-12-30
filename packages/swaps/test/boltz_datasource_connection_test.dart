import 'package:flutter_test/flutter_test.dart' show TestWidgetsFlutterBinding;

import 'support/real_swap_backends.dart';

import 'package:primitives/primitives.dart' show NetworkEnv;
import 'package:boltz_stream/boltz_stream.dart';
import 'package:swaps/src/data/boltz_api.dart';
import 'package:swaps/src/data/swap_storage.dart';
import 'package:swaps/src/domain/entities/swap_server_connection.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockRowStore extends Mock implements SwapRowStore {}

class _MockWebSocket extends Mock implements BoltzWebSocket {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late void Function() connected;
  late void Function(Object) connectFailed;
  late BoltzDatasource boltz;

  setUp(() {
    boltz = BoltzDatasource(
      environment: NetworkEnv.mainnet,
      url: 'boltz.test',
      boltzStore: SwapStorage(
        rows: _MockRowStore(),
        secrets: ReproKeychainBackend().capability,
      ),
      webSocketFactory:
          (url, {headers, onDone, onError, onConnected, onConnectFailed}) {
            connected = onConnected!;
            connectFailed = onConnectFailed!;
            final socket = _MockWebSocket();
            when(() => socket.stream).thenAnswer((_) => const Stream.empty());
            return socket;
          },
    );
  });

  test('reports each websocket connection attempt', () async {
    final events = <SwapServerConnection>[];
    final subscription = boltz.connectionStream.listen(events.add);
    boltz.subscribeToSwaps(['swap-1']);
    connectFailed(StateError('offline'));
    connected();
    boltz.resetStream();
    await Future<void>.delayed(Duration.zero);
    expect(events, [
      SwapServerConnection.connectFailed,
      SwapServerConnection.connected,
      SwapServerConnection.restarted,
    ]);
    await subscription.cancel();
  });

  test('nothing is reported after dispose', () async {
    final events = <SwapServerConnection>[];
    final subscription = boltz.connectionStream.listen(events.add);
    boltz.subscribeToSwaps(['swap-1']);
    boltz.dispose();
    connectFailed(StateError('offline'));
    await Future<void>.delayed(Duration.zero);
    expect(events, isEmpty);
    await subscription.cancel();
  });
}
