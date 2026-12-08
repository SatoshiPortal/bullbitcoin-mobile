import 'package:bull_exchange/src/default_wallets/domain/usecases/verify_default_wallets_usecase.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

import 'default_wallets_usecase_test_support.dart';

void main() {
  test('reads the default wallets for the session', () async {
    final calls = <String>[];
    final read = await VerifyDefaultWalletsUsecase(
      exchangeForTesting(
        access: fixedAccessForTesting(const ExchangeAccessSignedIn(dwSession)),
        getDefaultWallets: () async {
          calls.add('read');
          return const Ok(dwSaved);
        },
      ),
    ).execute(dwSession);
    expect(calls, ['read']);
    expect((read as Ok<DefaultWallets, ExchangeReadFailure>).value, dwSaved);
  });

  test('the read for another session is never sent', () async {
    var reads = 0;
    final read = await VerifyDefaultWalletsUsecase(
      exchangeForTesting(
        access: fixedAccessForTesting(const ExchangeAccessSignedIn(dwSession)),
        getDefaultWallets: () async {
          reads++;
          return const Ok(dwSaved);
        },
      ),
    ).execute(dwOtherSession);
    expect(
      read,
      isA<Err<DefaultWallets, ExchangeReadFailure>>().having(
        (r) => r.failure,
        'failure',
        isA<ExchangeSessionRejectedFailure>(),
      ),
    );
    expect(reads, 0);
  });
}
