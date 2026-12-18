import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/repositories/sp_account_repository.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/sp_session_guard.dart';
import 'package:silent/src/domain/usecases/retire_sp_session_usecase.dart';

class _Account extends Mock implements SpAccountRepository {}

void main() {
  test(
    'retirement waits for revoke and does not close an already retired session',
    () async {
      final account = _Account();
      final guard = SpSessionGuard();
      final entered = Completer<void>();
      final finish = Completer<void>();
      var live = true;
      final revoke = guard.exclusive(() async {
        entered.complete();
        await finish.future;
        live = false;
      });
      await entered.future;
      final retired = RetireSpSessionUsecase(
        guard,
        account,
        () => live,
      ).execute();
      await Future<void>.delayed(Duration.zero);
      verifyZeroInteractions(account);
      finish.complete();
      await revoke;
      expect(await retired, isA<Ok>());
      verifyZeroInteractions(account);
    },
  );

  test(
    'retirement releases the shared teardown guard on a failed close',
    () async {
      final account = _Account();
      const failure = SilentSessionBusy();
      when(account.dispose).thenAnswer((_) async => const Err(failure));
      final result = await RetireSpSessionUsecase(
        SpSessionGuard(),
        account,
        () => true,
      ).execute();
      expect(result, isA<Err<void, SilentFailure>>());
      verifyInOrder([
        account.beginTeardown,
        account.dispose,
        account.endTeardown,
      ]);
    },
  );
}
