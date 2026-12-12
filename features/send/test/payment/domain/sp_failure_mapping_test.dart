import 'package:send/src/payment/domain/send_failure.dart';
import 'package:send/src/payment/domain/sp_failure_mapping.dart';
import 'package:send/src/payment/domain/usecases/get_sp_network_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/prepare_sp_payment_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/refresh_sp_wallet_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/send_sp_payment_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/validate_sp_amount_for_send_usecase.dart';
import 'package:send/src/payment/domain/usecases/validate_sp_recipient_for_send_usecase.dart';
import 'package:silent/silent.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';

class _MockSpFacade extends Mock implements Silent {}

class _MockGetSpNetworkForSendUsecase extends Mock
    implements GetSpNetworkForSendUsecase {}

void main() {
  late _MockSpFacade facade;

  setUp(() {
    facade = _MockSpFacade();
  });

  SendFailure failureOf(Result<Object?, SendFailure> result) =>
      (result as Err<Object?, SendFailure>).failure;
  group('SilentFailure.toSendFailure', () {
    test('an amount below the minimum reports out-of-bounds from one sat', () {
      final failure =
          const SilentAmountBelowMinimum('below').toSendFailure()
              as SendAmountOutOfBoundsFailure;

      expect(failure.minimumSat, BigInt.one);
      expect(failure.logMessage, 'below');
    });

    test('an amount over the balance reports insufficient balance', () {
      final failure = const SilentAmountExceedsBalance('exceeds')
          .toSendFailure();

      expect(failure, isA<SendInsufficientBalanceFailure>());
      expect(failure!.logMessage, 'exceeds');
    });

    test('a wrong-network address reports the mismatch', () {
      final failure = const SilentAddressNetworkMismatch('wrong network')
          .toSendFailure();

      expect(failure, isA<SendAddressNetworkMismatchFailure>());
      expect(failure!.logMessage, 'wrong network');
    });

    test('an unrecognized address reports an invalid payment request', () {
      final failure = const SilentInvalidAddress('unsupported').toSendFailure();

      expect(failure, isA<SendInvalidPaymentRequestFailure>());
      expect(failure!.logMessage, 'unsupported');
    });

    test('the failures the user cannot act on map to nothing', () {
      expect(const SilentUnexpected('boom').toSendFailure(), isNull);
      expect(const SilentNotSetUp().toSendFailure(), isNull);
      expect(const SilentSessionBusy().toSendFailure(), isNull);
      expect(const SilentBackendUnreachable('down').toSendFailure(), isNull);
      expect(const SilentSimulationDrifted('drift').toSendFailure(), isNull);
    });
  });

  // Each wrapper picks its own generic for a failure the mapping leaves
  // unmapped, so the send flow never shows a raw SP message.
  group('wrapper fallbacks', () {
    test('the network read accepts a live Regtest session', () async {
      when(facade.network).thenAnswer(
        (_) async =>
            const Ok<BitcoinNetwork?, SilentFailure>(BitcoinNetwork.regtest),
      );

      final result = await GetSpNetworkForSendUsecase(facade).execute();

      expect(
        result,
        isA<Ok<BitcoinNetwork, SendFailure>>().having(
          (result) => result.value,
          'network',
          BitcoinNetwork.regtest,
        ),
      );
    });

    for (final (network, message) in [
      (BitcoinNetwork.signet, 'unsupported network'),
      (null, 'no live SP session to read the network from'),
    ]) {
      test('the network read refuses a $network session', () async {
        when(
          facade.network,
        ).thenAnswer((_) async => Ok<BitcoinNetwork?, SilentFailure>(network));

        final result = await GetSpNetworkForSendUsecase(facade).execute();

        expect(failureOf(result), isA<SendUnexpectedFailure>());
        expect(failureOf(result).logMessage, message);
      });
    }

    test('the network read reports an unexpected failure', () async {
      when(facade.network).thenAnswer(
        (_) async =>
            const Err<BitcoinNetwork?, SilentFailure>(SilentUnexpected('read')),
      );

      final result = await GetSpNetworkForSendUsecase(facade).execute();

      expect(failureOf(result), isA<SendUnexpectedFailure>());
      expect(failureOf(result).logMessage, 'read');
    });

    test('the wallet refresh reports an unexpected failure', () async {
      when(facade.refresh).thenAnswer(
        (_) async => const Err<SilentWallet?, SilentFailure>(
          SilentUnexpected('refresh'),
        ),
      );

      final result = await RefreshSpWalletForSendUsecase(
        facade,
        _MockGetSpNetworkForSendUsecase(),
      ).execute();

      expect(failureOf(result), isA<SendUnexpectedFailure>());
    });

    test('the amount check reports an unexpected failure', () async {
      when(() => facade.validateAmount(Sats.zero)).thenAnswer(
        (_) async => const Err<Sats, SilentFailure>(SilentNotSetUp()),
      );

      final result = await ValidateSpAmountForSendUsecase(facade)
          .execute(Sats.zero);

      expect(failureOf(result), isA<SendUnexpectedFailure>());
    });

    test('the recipient check reports an invalid payment request', () async {
      when(
        () => facade.validateRecipient(
          input: 'sp1qexample',
          amountSat: Sats.zero,
          isMax: false,
        ),
      ).thenAnswer(
        (_) async =>
            const Err<SilentRecipient, SilentFailure>(SilentSessionBusy()),
      );

      final result = await ValidateSpRecipientForSendUsecase(facade)
          .execute(input: 'sp1qexample', amountSat: Sats.zero, isMax: false);

      expect(failureOf(result), isA<SendInvalidPaymentRequestFailure>());
    });

    test('a prepare failure reports a build failure', () async {
      when(
        () => facade.preparePayment(
          recipients: const [],
          feerateSatVb: BigInt.one,
        ),
      ).thenAnswer(
        (_) async => const Err<SilentTxDraft, SilentFailure>(
          SilentBackendUnreachable('down'),
        ),
      );

      final result = await PrepareSpPaymentForSendUsecase(facade)
          .execute(recipients: const [], fee: null);

      expect(failureOf(result), isA<SendTransactionBuildFailure>());
      expect(failureOf(result).logMessage, 'down');
    });

    test('every broadcast failure reports a broadcast failure', () async {
      final draft = SilentTxDraft(
        id: 'draft-1',
        inputs: const [],
        outputs: const [],
        feeSat: Sats.zero,
        changeSat: Sats.zero,
      );
      when(() => facade.sendPayment(draft: draft)).thenAnswer(
        (_) async => const Err<String, SilentFailure>(
          SilentAmountExceedsBalance('exceeds'),
        ),
      );

      final result = await SendSpPaymentForSendUsecase(facade)
          .execute(draft: draft);

      final failure = failureOf(result) as SendTransactionConfirmationFailure;
      expect(failure.isBroadcastFailure, isTrue);
      expect(failure.logMessage, 'exceeds');
    });
  });
}
