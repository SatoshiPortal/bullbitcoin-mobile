import 'package:bull_exchange/src/withdraw/domain/usecases/load_withdraw_context_usecase.dart';
import 'package:bull_exchange/src/withdraw/domain/withdraw_state.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import '../../withdraw_fixtures.dart';

void main() {
  test('opens with the session account summary', () async {
    final asked = <ExchangeEnvironment?>[];
    final read = await LoadWithdrawContextUsecase(
      exchangeForTesting(
        getUserSummary: (environment) async {
          asked.add(environment);
          return Ok(withdrawSummary);
        },
        access: fixedAccessForTesting(ExchangeAccessSignedIn(withdrawSession)),
      ),
    ).execute(withdrawSession);
    final context = (read as Ok<WithdrawContext, ExchangeReadFailure>).value;
    expect(context.summary, withdrawSummary);
    expect(asked, [ExchangeEnvironment.mainnet]);
  });

  test('a failed summary read is the answer', () async {
    final read = await LoadWithdrawContextUsecase(
      exchangeForTesting(
        getUserSummary: (_) async => const Err(
          ExchangeSessionRejectedFailure(ExchangeSessionRejection.server),
        ),
      ),
    ).execute(withdrawSession);
    expect(
      read,
      isA<Err<WithdrawContext, ExchangeReadFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<ExchangeSessionRejectedFailure>(),
      ),
    );
  });
}
