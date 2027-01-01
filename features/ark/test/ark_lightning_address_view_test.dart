import 'package:ark/ark.dart';
import 'package:bull_ark/src/domain/ark_failure.dart';
import 'package:bull_ark/src/domain/ark_lightning_address.dart';
import 'package:bull_ark/src/presentation/ark_lightning_address_cubit.dart';
import 'package:bull_ark/src/views/ark_lightning_address_view.dart';
import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:receive_pages/receive_pages.dart' show ReceiveLocalizations;

import 'ark_operations_test.dart' show account;

/// A Lightning address server that answers as told.
class LightningPort implements ArkLightningAddressPort {
  String? address;
  final handles = <String>[];
  ArkLightningAddressOutcome? Function(String handle) answer = (handle) =>
      ArkLightningAddressRegistered('$handle@pay.example.com');

  @override
  String get domain => 'pay.example.com';

  @override
  Future<Result<String?, ArkFailure>> saved(ArkAccountId account) async =>
      Ok(address);

  @override
  Future<Result<String?, ArkFailure>> read(ArkAccountId account) async =>
      Ok(address);

  @override
  Future<Result<ArkLightningAddressOutcome, ArkFailure>> register(
    ArkAccountId account,
    String handle,
  ) async {
    handles.add(handle);
    final outcome = answer(handle);
    if (outcome == null) return const Err(ArkServiceUnavailableFailure());
    if (outcome case ArkLightningAddressRegistered(:final address)) {
      this.address = address;
    }
    return Ok(outcome);
  }
}

void main() {
  late LightningPort port;
  late ArkLightningAddressCubit cubit;

  Future<void> open(WidgetTester tester) async {
    cubit = ArkLightningAddressCubit(port, account: account());
    addTearDown(cubit.close);
    await cubit.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        localizationsDelegates: const [
          ReceiveLocalizations.delegate,
          BullUiLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: ArkLightningAddressView(cubit: cubit),
      ),
    );
    await tester.pump();
  }

  setUp(() => port = LightningPort());

  testWidgets('the handle is typed in lowercase and only a valid one can be '
      'set up', (tester) async {
    await open(tester);
    final field = find.byType(EditableText);

    await tester.tap(find.text('SET UP'), warnIfMissed: false);
    await tester.pump();
    expect(port.handles, isEmpty);

    await tester.enterText(field, 'Alice Smith');
    await tester.pump();
    expect(find.text('alice smith@pay.example.com'), findsOneWidget);
    await tester.tap(find.text('SET UP'), warnIfMissed: false);
    await tester.pump();
    expect(port.handles, isEmpty);

    await tester.enterText(field, 'Alice');
    await tester.pump();
    expect(find.text('alice@pay.example.com'), findsOneWidget);
    await tester.tap(find.text('SET UP'));
    await tester.pumpAndSettle();
    expect(port.handles, ['alice']);
    expect(find.text('YOUR LIGHTNING ADDRESS'), findsOneWidget);
    expect(find.text('alice@pay.example.com'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('SET UP'), findsNothing);
  });

  testWidgets('a refusal shows its reason until the handle is edited', (
    tester,
  ) async {
    await open(tester);
    final field = find.byType(EditableText);
    for (final (handle, refusal, shown) in [
      (
        'alice',
        const ArkLightningAddressRefused(
          ArkLightningAddressRefusal.taken,
          'that Lightning address is taken',
        ),
        'That Lightning address is taken.',
      ),
      (
        'admin',
        const ArkLightningAddressRefused(
          ArkLightningAddressRefusal.reserved,
          'that Lightning address is reserved',
        ),
        'That Lightning address is reserved.',
      ),
      (
        'carol',
        const ArkLightningAddressRefused(
          ArkLightningAddressRefusal.clock,
          'the registration timestamp is too far from the current time',
        ),
        'The clock of this phone is off. Set the right time and try again.',
      ),
      (
        'dave',
        const ArkLightningAddressRefused(
          ArkLightningAddressRefusal.other,
          'unsupported currency XXX: posd quotes USD',
        ),
        'unsupported currency XXX: posd quotes USD',
      ),
    ]) {
      port.answer = (_) => refusal;
      await tester.enterText(field, handle);
      await tester.pump();
      await tester.tap(find.text('SET UP'));
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget, reason: handle);
      expect(find.text('YOUR LIGHTNING ADDRESS'), findsNothing);

      await tester.enterText(field, '${handle}2');
      await tester.pump();
      expect(find.text(shown), findsNothing, reason: handle);
    }
    expect(port.address, isNull);
  });

  testWidgets('a server that does not answer leaves the form to try again', (
    tester,
  ) async {
    await open(tester);
    port.answer = (_) => null;
    await tester.enterText(find.byType(EditableText), 'alice');
    await tester.pump();
    await tester.tap(find.text('SET UP'));
    await tester.pumpAndSettle();
    expect(find.text('Ark is unavailable. Try again.'), findsOneWidget);

    port.answer = (handle) =>
        ArkLightningAddressRegistered('$handle@pay.example.com');
    await tester.tap(find.text('SET UP'));
    await tester.pumpAndSettle();
    expect(find.text('YOUR LIGHTNING ADDRESS'), findsOneWidget);
  });

  testWidgets('a wallet with an address copies it and offers no form', (
    tester,
  ) async {
    port.address = 'alice@pay.example.com';
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(tester);
    expect(find.byType(EditableText), findsNothing);
    await tester.tap(find.text('COPY'));
    await tester.pump();
    expect(copied, 'alice@pay.example.com');
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
