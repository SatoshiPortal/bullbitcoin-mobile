import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:transactions/testing.dart';

class _MockPayjoinPolicyAccess extends Mock implements PayjoinPolicyAccess {}

void main() {
  late _MockPayjoinPolicyAccess policy;
  late GetPayjoinReceiveMinimumUsecase usecase;

  setUp(() {
    policy = _MockPayjoinPolicyAccess();
    usecase = GetPayjoinReceiveMinimumUsecase(policy);
  });

  test('reads the stored receive minimum in sats', () async {
    when(() => policy.load()).thenAnswer(
      (_) async => Ok<PayjoinPolicy, PayjoinFailure>(
        PayjoinPolicy.defaults().copyWith(minimumAmount: Sats.fromInt(25000)),
      ),
    );

    expect(await usecase.execute(), 25000);
  });

  test('reports no minimum when the policy cannot be read', () async {
    when(() => policy.load()).thenAnswer(
      (_) async =>
          const Err<PayjoinPolicy, PayjoinFailure>(PayjoinUnavailableFailure()),
    );

    expect(await usecase.execute(), isNull);
  });

  test('reports no minimum when the read throws', () async {
    when(() => policy.load()).thenThrow(StateError('storage is closed'));

    expect(await usecase.execute(), isNull);
  });
}
