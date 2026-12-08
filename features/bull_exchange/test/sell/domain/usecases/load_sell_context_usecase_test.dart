import 'package:bull_exchange/src/sell/domain/sell_state.dart';
import 'package:bull_exchange/src/sell/domain/usecases/load_sell_context_usecase.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import '../../sell_fixtures.dart';

void main() {
  test('opens with the session account summary', () async {
    final asked = <ExchangeEnvironment?>[];
    final read = await LoadSellContextUsecase(
      exchangeForTesting(
        getUserSummary: (environment) async {
          asked.add(environment);
          return Ok(sellSummary);
        },
        access: fixedAccessForTesting(ExchangeAccessSignedIn(sellSession)),
      ),
    ).execute(sellSession);
    final context = (read as Ok<SellContext, ExchangeReadFailure>).value;
    expect(context.summary, sellSummary);
    expect(asked, [ExchangeEnvironment.mainnet]);
  });

  test('a failed summary read is the answer', () async {
    final read = await LoadSellContextUsecase(
      exchangeForTesting(
        getUserSummary: (_) async => const Err(
          ExchangeSessionRejectedFailure(ExchangeSessionRejection.server),
        ),
      ),
    ).execute(sellSession);
    expect(
      read,
      isA<Err<SellContext, ExchangeReadFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<ExchangeSessionRejectedFailure>(),
      ),
    );
  });
}
