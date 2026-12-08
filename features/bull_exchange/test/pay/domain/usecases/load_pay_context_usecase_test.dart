import 'package:bull_exchange/src/pay/domain/pay_state.dart';
import 'package:bull_exchange/src/pay/domain/usecases/load_pay_context_usecase.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import '../../pay_fixtures.dart';

void main() {
  test('opens with the session account summary', () async {
    final asked = <ExchangeEnvironment?>[];
    final read = await LoadPayContextUsecase(
      exchangeForTesting(
        getUserSummary: (environment) async {
          asked.add(environment);
          return Ok(paySummary);
        },
        access: fixedAccessForTesting(ExchangeAccessSignedIn(paySession)),
      ),
    ).execute(paySession);
    final context = (read as Ok<PayContext, ExchangeReadFailure>).value;
    expect(context.summary, paySummary);
    expect(asked, [ExchangeEnvironment.mainnet]);
  });

  test('a failed summary read is the answer', () async {
    final read = await LoadPayContextUsecase(
      exchangeForTesting(
        getUserSummary: (_) async => const Err(
          ExchangeSessionRejectedFailure(ExchangeSessionRejection.server),
        ),
      ),
    ).execute(paySession);
    expect(
      read,
      isA<Err<PayContext, ExchangeReadFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<ExchangeSessionRejectedFailure>(),
      ),
    );
  });
}
