import 'dart:async';

import 'package:ark/ark.dart';
import 'package:bull_ark/src/data/ark_repository_impl.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/usecases/create_ark_receive_usecase.dart';
import 'package:bull_ark/src/domain/usecases/read_ark_usecase.dart';
import 'package:bull_ark/src/domain/usecases/request_ark_receive_usecase.dart';
import 'package:bull_ark/src/presentation/ark_receive_cubit.dart';
import 'package:bull_ark/src/views/ark_receive_view.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullTextLink, BullAmountSnapshot, BullButton, BullQrCode;
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:receive_pages/receive_pages.dart'
    show ReceiveInvoiceData, ReceiveQrPage;

import 'ark_information_widget_test.dart' show app;
import 'ark_operations_test.dart' show account, Preferences;
import 'fake_ark_client.dart';

class DelayedReceive extends FakeArkClient {
  final reply = Completer<Result<ArkReceiveDestination, ArkWalletFailure>>();
  @override
  Future<Result<ArkReceiveDestination, ArkWalletFailure>> receive(
    ArkAccountId account,
    ArkReceiveRequest request,
  ) {
    calls.add('receive');
    arguments.add((account, request));
    return reply.future;
  }
}

ArkReceiveDestination destination() => ArkReceiveDestination(
  kind: ArkDestinationKind.bolt11,
  value: 'lnbcrt1public-test-invoice',
  fee: Sats.fromInt(100),
  net: Sats.fromInt(900),
  expiresAt: DateTime.utc(2100),
);

ArkReceiveCubit controller(
  FakeArkClient client, {
  Preferences? preferences,
  ArkAccountId? id,
  bool watching = false,
}) => ArkReceiveCubit(
  RequestArkReceiveUsecase(
    CreateArkReceiveUsecase(
      ArkRepositoryImpl(client),
      preferences ?? Preferences(),
    ),
  ),
  account: id ?? account(),
  read: watching ? ReadArkUsecase(ArkRepositoryImpl(client)) : null,
);

ArkMovement arrived(
  String id, {
  ArkMovementKind kind = ArkMovementKind.lightningReceive,
  int sats = 900,
}) => ArkMovement(
  id: id,
  kind: kind,
  status: ArkMovementStatus.successful,
  direction: ArkMovementDirection.incoming,
  amount: Sats.fromInt(sats),
  positiveEffectiveAmount: true,
);

Result<ArkSnapshot, ArkWalletFailure> history(List<ArkMovement> movements) =>
    Ok(
      ArkSnapshot(
        account: account(),
        revision: 1,
        observedAt: DateTime.utc(2026, 11, 25),
        movements: movements,
      ),
    );

final createInvoice = find.widgetWithText(BullButton, 'CREATE INVOICE');

ReceiveInvoiceData? invoiceData(WidgetTester tester) =>
    tester.widget<ReceiveQrPage>(find.byType(ReceiveQrPage)).invoice;

/// Answers busy [busyFor] times, then its destination.
class BusyReceive extends FakeArkClient {
  int busyFor;
  BusyReceive(this.busyFor);
  @override
  Future<Result<ArkReceiveDestination, ArkWalletFailure>> receive(
    ArkAccountId account,
    ArkReceiveRequest request,
  ) async => busyFor-- > 0
      ? const Err(ArkWriterBusyFailure())
      : await super.receive(account, request);
}

/// Holds back the invoice only.
class DelayedInvoice extends FakeArkClient {
  final invoice = Completer<Result<ArkReceiveDestination, ArkWalletFailure>>();
  @override
  Future<Result<ArkReceiveDestination, ArkWalletFailure>> receive(
    ArkAccountId account,
    ArkReceiveRequest request,
  ) => request is ArkBolt11ReceiveRequest
      ? invoice.future
      : super.receive(account, request);
}

void main() {
  test('a request that finds Ark synchronizing waits for it', () async {
    final client = BusyReceive(2)..destination = Ok(destination());
    final waits = <Duration>[];
    final result = await CreateArkReceiveUsecase(
      ArkRepositoryImpl(client),
      Preferences(),
      wait: (delay) async => waits.add(delay),
    ).execute(account(), ArkReceiveRequest.arkAddress());
    expect(result, isA<Ok<ArkReceiveDestination, ArkFailure>>());
    expect(waits, hasLength(2));
    // Asked once: the busy refusals made nothing.
    expect(client.calls, ['receive']);
  });
  testWidgets('the payment of the shown invoice opens once it arrives', (
    tester,
  ) async {
    final changes = StreamController<Result<ArkSnapshot, ArkWalletFailure>>();
    final client = FakeArkClient()
      ..destination = Ok(destination())
      ..snapshot = history([arrived('old')])
      ..changes = changes.stream;
    final cubit = controller(client, watching: true);
    addTearDown(changes.close);
    addTearDown(cubit.close);
    final opened = <String>[];
    await tester.pumpWidget(
      app(
        ArkReceiveView(
          cubit: cubit,
          lightning: true,
          onReceived: (movement) => opened.add(movement.id),
        ),
      ),
    );
    await cubit.request(lightning: true, amount: '1000');
    await tester.pumpAndSettle();

    // Not its own: another amount, and an Ark payment.
    changes.add(
      history([
        arrived('old'),
        arrived('other', sats: 500),
        arrived('ark', kind: ArkMovementKind.payment),
      ]),
    );
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.byType(ReceiveQrPage), findsOneWidget);

    changes.add(history([arrived('paid'), arrived('old')]));
    await tester.pump();
    changes.add(history([arrived('later'), arrived('paid')]));
    await tester.pump();
    expect(opened, ['paid'], reason: 'once, whatever follows');
  });
  test('an address waits for an Ark payment', () async {
    final changes = StreamController<Result<ArkSnapshot, ArkWalletFailure>>();
    final client = FakeArkClient()
      ..destination = Ok(
        ArkReceiveDestination(kind: ArkDestinationKind.ark, value: 'tark1test'),
      )
      ..snapshot = history([])
      ..changes = changes.stream;
    final cubit = controller(client, watching: true);
    addTearDown(changes.close);
    addTearDown(cubit.close);
    await cubit.request(lightning: false, amount: '');
    changes.add(history([arrived('lightning')]));
    await pumpEventQueue();
    expect(cubit.state, isA<ArkReceiveReady>());
    changes.add(history([arrived('ark', kind: ArkMovementKind.payment)]));
    await pumpEventQueue();
    expect(
      cubit.state,
      isA<ArkReceiveReceived>().having((s) => s.movement.id, 'id', 'ark'),
    );
  });
  testWidgets(
    'already-ready Lightning request labels and encodes its actual kind',
    (tester) async {
      final client = FakeArkClient()..destination = Ok(destination());
      final cubit = controller(client);
      addTearDown(cubit.close);
      await cubit.request(lightning: true, amount: '1000');
      await tester.pumpWidget(app(ArkReceiveView(cubit: cubit)));
      await tester.pumpAndSettle();
      // Already ready: nothing is requested again on open.
      expect(client.calls, ['receive']);
      final qr = tester.widget<BullQrCode>(find.byType(BullQrCode));
      expect(qr.data, destination().value);
      // The button copies exactly the displayed value.
      final copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') copied.add(call.arguments);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.tap(find.text('COPY INVOICE'));
      await tester.pump();
      expect(copied, [
        {'text': destination().value},
      ]);
      expect(find.text('Copied to clipboard'), findsOneWidget);
      expect(client.calls, ['receive']);
      await tester.pump(const Duration(seconds: 4)); // Snackbar timer.
    },
  );
  testWidgets(
    'replacement account drops form state and ignores the old pending invoice',
    (tester) async {
      final oldClient = DelayedReceive();
      final old = controller(oldClient);
      final newAccount = ArkAccountId(
        parent: Fingerprint('22334455'),
        network: account().network,
        serverIdentity: account().serverIdentity,
      );
      final newClient = FakeArkClient()
        ..destination = Ok(
          ArkReceiveDestination(
            kind: ArkDestinationKind.ark,
            value: 'new-public-ark-address',
          ),
        );
      final replacement = controller(newClient, id: newAccount);
      addTearDown(old.close);
      addTearDown(replacement.close);
      await tester.pumpWidget(app(ArkReceiveView(cubit: old)));
      // The old owner's automatic Ark address request stays pending.
      await tester.pump();
      expect(oldClient.calls, ['receive']);
      await tester.tap(find.text('LIGHTNING'));
      await tester.pump();
      expect(find.byType(TextField), findsOneWidget);
      await tester.pumpWidget(app(ArkReceiveView(cubit: replacement)));
      await tester.pump();
      final amountFieldsAfterReplacement = find
          .byType(TextField)
          .evaluate()
          .length;
      // The replacement asks for its own Ark address, as on opening.
      await tester.pumpAndSettle();
      oldClient.reply.complete(Ok(destination()));
      await tester.pumpAndSettle();
      expect(amountFieldsAfterReplacement, 0);
      expect(
        tester.widget<BullQrCode>(find.byType(BullQrCode)).data,
        'new-public-ark-address',
      );
      final command = newClient.arguments
          .whereType<(ArkAccountId, ArkReceiveRequest)>()
          .single;
      expect(command.$1, newAccount);
      expect(command.$2, isA<ArkAddressReceiveRequest>());
      expect(oldClient.calls, ['receive']);
      expect(newClient.calls, ['receive']);
    },
  );

  testWidgets(
    'unavailable backend renders a localized failure without invented receive data',
    (tester) async {
      final client = FakeArkClient()
        ..destination = const Err(ArkUnavailableFailure());
      final cubit = controller(client);
      addTearDown(cubit.close);
      // Opening asks for the Ark address once; its refusal shows in red.
      await tester.pumpWidget(app(ArkReceiveView(cubit: cubit)));
      await tester.pumpAndSettle();
      expect(find.text('Ark is unavailable. Try again.'), findsOneWidget);
      expect(find.byType(BullTextLink), findsNothing);
      expect(find.byType(BullQrCode), findsNothing);
      expect(client.calls, ['receive']);
    },
  );

  test(
    'editing cannot admit a second receive before the first future settles',
    () async {
      final client = DelayedReceive();
      final cubit = controller(client);
      addTearDown(cubit.close);
      final pending = cubit.request(lightning: true, amount: '1000');
      cubit.edit();
      final second = cubit.request(lightning: true, amount: '2000');
      client.reply.complete(Ok(destination()));
      await Future.wait([pending, second]);
      expect(client.calls, ['receive']);
      expect(cubit.state, isA<ArkReceiveEditing>());
    },
  );

  test(
    'edited pending request stays busy and never publishes its old destination',
    () async {
      final client = DelayedReceive();
      final cubit = controller(client);
      addTearDown(cubit.close);
      final pending = cubit.request(lightning: true, amount: '1000');
      cubit.edit();
      final whilePending = cubit.state;
      client.reply.complete(Ok(destination()));
      await pending;
      expect(whilePending, isA<ArkReceiveLoading>());
      expect(cubit.state, isA<ArkReceiveEditing>());
    },
  );

  test(
    'amount and account are captured without a quote or automatic spend',
    () async {
      final client = FakeArkClient()..destination = Ok(destination());
      final cubit = controller(client);
      addTearDown(cubit.close);
      await cubit.request(lightning: true, amount: '1000');
      expect(client.calls, ['receive']);
      final command = client.arguments
          .whereType<(ArkAccountId, ArkReceiveRequest)>()
          .single;
      expect(command.$1, account());
      expect(
        command.$2,
        isA<ArkBolt11ReceiveRequest>().having(
          (r) => r.amount.value,
          'invoice amount',
          BigInt.from(1000),
        ),
      );
      expect(cubit.state, isA<ArkReceiveReady>());
    },
  );

  test(
    'off and invalid amount remain typed refusals with no native call',
    () async {
      final client = FakeArkClient();
      final preferences = Preferences()..enabled = false;
      final cubit = controller(client, preferences: preferences);
      addTearDown(cubit.close);
      await cubit.request(lightning: false, amount: '');
      expect(
        cubit.state,
        isA<ArkReceiveEditing>().having(
          (s) => s.failure,
          'off',
          isA<ArkDisabledFailure>(),
        ),
      );
      preferences.enabled = true;
      await cubit.request(lightning: true, amount: '1.5');
      expect(
        cubit.state,
        isA<ArkReceiveEditing>().having(
          (s) => s.failure,
          'invalid amount',
          isA<ArkInvalidRequestFailure>(),
        ),
      );
      expect(client.calls, isEmpty);
    },
  );

  testWidgets(
    'saved receive fee and net render exact amounts with explicit sats labels',
    (tester) async {
      final client = FakeArkClient()
        ..destination = Ok(
          ArkReceiveDestination(
            kind: ArkDestinationKind.ark,
            value: 'public-ark-address',
          ),
        );
      final cubit = controller(client);
      addTearDown(cubit.close);
      await tester.pumpWidget(app(ArkReceiveView(cubit: cubit)));
      await tester.pumpAndSettle();
      // Opening asked for the Ark address only.
      expect(client.calls, ['receive']);
      client.destination = Ok(destination());
      await tester.tap(find.text('LIGHTNING'));
      await tester.pump();
      expect(tester.widget<BullButton>(createInvoice).disabled, true);
      await tester.enterText(find.byType(TextField), '1000');
      await tester.pump();
      expect(client.calls, ['receive']);
      await tester.tap(createInvoice);
      await tester.pumpAndSettle();
      expect(createInvoice, findsNothing);
      final invoice = invoiceData(tester);
      expect(invoice?.amount.sats, 1000);
      expect(invoice?.fees?.sats, 100);
      expect(invoice?.net?.sats, 900);
      expect(client.calls, ['receive', 'receive']);
      expect(
        client.arguments.whereType<(ArkAccountId, ArkReceiveRequest)>().last.$2,
        isA<ArkBolt11ReceiveRequest>().having(
          (r) => r.amount.value,
          'invoice amount',
          BigInt.from(1000),
        ),
      );
    },
  );

  testWidgets('hidden amounts mask the saved receive fee and net', (
    tester,
  ) async {
    final client = FakeArkClient()
      ..destination = Ok(
        ArkReceiveDestination(
          kind: ArkDestinationKind.ark,
          value: 'public-ark-address',
        ),
      );
    final cubit = controller(client);
    addTearDown(cubit.close);
    await tester.pumpWidget(
      app(
        ArkReceiveView(cubit: cubit),
        amountPreferences: const BullAmountSnapshot(
          unit: BitcoinUnit.sats,
          hideAmounts: true,
          isReady: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    client.destination = Ok(destination());
    await tester.tap(find.text('LIGHTNING'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '1000');
    await tester.pump();
    await tester.tap(createInvoice);
    await tester.pumpAndSettle();
    expect(find.text('COPY INVOICE'), findsOneWidget);
    for (final amount in ['100', '900', '1,000']) {
      expect(find.textContaining(amount), findsNothing);
    }
  });

  testWidgets('leaving an unfinished invoice still shows the address', (
    tester,
  ) async {
    final client = DelayedInvoice()
      ..destination = Ok(
        ArkReceiveDestination(
          kind: ArkDestinationKind.ark,
          value: 'public-ark-address',
        ),
      );
    final cubit = controller(client);
    addTearDown(cubit.close);
    await tester.pumpWidget(app(ArkReceiveView(cubit: cubit)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('LIGHTNING'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '1000');
    await tester.pump();
    await tester.tap(createInvoice);
    await tester.pump();
    await tester.tap(find.text('ARK'));
    await tester.pump();
    client.invoice.complete(Ok(destination()));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullQrCode>(find.byType(BullQrCode)).data,
      'public-ark-address',
    );
  });
}
