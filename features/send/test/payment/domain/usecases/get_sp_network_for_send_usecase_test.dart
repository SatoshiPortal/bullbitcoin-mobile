import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/domain/usecases/get_sp_network_for_send_usecase.dart';
import 'package:silent/silent.dart';

class _MockSilent extends Mock implements Silent {}

void main() {
  final silent = _MockSilent();
  final usecase = GetSpNetworkForSendUsecase(silent);

  for (final network in BitcoinNetwork.values) {
    test(
      '$network can send exactly where Silent Payments is offered',
      () async {
        when(silent.network).thenAnswer((_) async => Ok(network));

        final result = await usecase.execute();

        if (NetworkCapabilities.supports(
          network,
          NetworkCapability.silentPayments,
        )) {
          expect((result as Ok<BitcoinNetwork, SendFailure>).value, network);
        } else {
          expect(result, isA<Err<BitcoinNetwork, SendFailure>>());
        }
      },
    );
  }

  test('no live session is a failure, never a guess', () async {
    when(silent.network).thenAnswer((_) async => const Ok(null));

    expect(await usecase.execute(), isA<Err<BitcoinNetwork, SendFailure>>());
  });
}
