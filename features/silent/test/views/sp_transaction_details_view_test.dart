import 'package:mempool/mempool.dart';
import 'package:flutter/services.dart';
import 'package:primitives/primitives.dart';
import 'package:silent/src/presentation/sp_cubit.dart';
import 'package:bull_ui/testing.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullAmountScope,
        BullAmountSnapshot,
        BullButton,
        BullGlyph,
        BullGlyphShape,
        BullIdentifierSheet,
        BullIdentifierShareUnavailable,
        BullShareIdentifier,
        BullThemeX,
        bullShortIdentifier,
        bullUiLocalizationsDelegate;
import 'package:silent/src/views/sp_transaction_details_view.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:silent/localizations.dart';

import '../sp_cubit_harness.dart';

class _Links extends Mock implements MempoolLinks {}

// BullTopBar renders its title in uppercase.
Finder _barTitle(String text) => find.text(text.toUpperCase());

SpPayment _payment({
  BitcoinNetwork? network = BitcoinNetwork.mainnet,
  required String txid,
  required SpPaymentDirection direction,
  required SpPaymentStatus status,
  required Sats amountSat,
  Sats? feeSat,
  int? height,
  BigInt? timestamp,
  bool hasSpOutput = false,
}) {
  try {
    return Function.apply(SpPayment.new, const [], {
      #network: network,
      #txid: txid,
      #direction: direction,
      #status: status,
      #amountSat: amountSat,
      #feeSat: feeSat,
      #height: height,
      #timestamp: timestamp,
      #hasSpOutput: hasSpOutput,
    }) as SpPayment;
  } on NoSuchMethodError {
    return SpPayment(
      txid: txid,
      direction: direction,
      status: status,
      amountSat: amountSat,
      feeSat: feeSat,
      height: height,
      timestamp: timestamp,
      hasSpOutput: hasSpOutput,
    );
  }
}

Widget _buildPage(
  SpCubit cubit,
  SpPayment payment, {
  BullShareIdentifier? shareIdentifier,
}) => MaterialApp(
  theme: ThemeData(extensions: testBullExtensions),
  localizationsDelegates: const [
    ...SilentLocalizations.localizationsDelegates,
    bullUiLocalizationsDelegate,
  ],
  supportedLocales: SilentLocalizations.supportedLocales,
  builder: (_, child) => BullAmountScope(
    snapshot: const BullAmountSnapshot(
      unit: BitcoinUnit.sats,
      hideAmounts: false,
      isReady: true,
    ),
    writeUnit: (_) async => false,
    child: child ?? const SizedBox.shrink(),
  ),
  home: BlocProvider<SpCubit>.value(
    value: cubit,
    child: SpTransactionDetailsView(
      payment: payment,
      shareIdentifier: shareIdentifier,
    ),
  ),
);

void main() {
  late SpCubit cubit;

  final incomingPayment = _payment(
    network: BitcoinNetwork.mainnet,
    txid: 'aabbccdd' * 8,
    direction: SpPaymentDirection.receive,
    status: SpPaymentStatus.verified,
    amountSat: Sats.fromInt(5000),
    height: 800000,
  );

  final outgoingPayment = _payment(
    txid: '11223344' * 8,
    direction: SpPaymentDirection.send,
    status: SpPaymentStatus.unconfirmed,
    amountSat: Sats.fromInt(2500),
    feeSat: Sats.fromInt(150),
  );

  setUp(() {
    final harness = SpCubitHarness();
    when(() => harness.watchUsecase.execute())
        .thenAnswer((_) => const Stream.empty());

    cubit = harness.build();
  });

  tearDown(() => cubit.close());

  testWidgets('titles a verified incoming payment Received', (tester) async {
    await tester.pumpWidget(_buildPage(cubit, incomingPayment));

    expect(_barTitle('Received'), findsOneWidget);
  });

  testWidgets('shows amount for incoming payment', (tester) async {
    await tester.pumpWidget(_buildPage(cubit, incomingPayment));

    expect(find.text('+5,000'), findsOneWidget);
  });

  testWidgets('shows Confirmed when block height is set', (tester) async {
    await tester.pumpWidget(_buildPage(cubit, incomingPayment));

    expect(find.text('Confirmed'), findsOneWidget);
  });

  testWidgets('shows Unconfirmed when no height', (tester) async {
    await tester.pumpWidget(_buildPage(cubit, outgoingPayment));

    expect(find.text('Unconfirmed'), findsOneWidget);
  });

  testWidgets('shows Verifying for confirmed unverified payments', (
    tester,
  ) async {
    final payment = _payment(
      txid: '55667788' * 8,
      direction: SpPaymentDirection.receive,
      status: SpPaymentStatus.confirmedUnverified,
      amountSat: Sats.fromInt(3000),
      height: 800001,
    );

    await tester.pumpWidget(_buildPage(cubit, payment));

    expect(find.text('Verifying'), findsOneWidget);
  });

  testWidgets('shows failed verification with error color', (tester) async {
    final payment = _payment(
      txid: '99aabbcc' * 8,
      direction: SpPaymentDirection.send,
      status: SpPaymentStatus.verifyFailed,
      amountSat: Sats.fromInt(4000),
    );

    await tester.pumpWidget(_buildPage(cubit, payment));

    final context = tester.element(find.text('Verification failed'));
    final label = tester.widget<Text>(find.text('Verification failed'));
    expect(find.text('Verification failed'), findsOneWidget);
    expect(label.style?.color, context.bull.error);
  });

  testWidgets('shows fee when present', (tester) async {
    await tester.pumpWidget(_buildPage(cubit, outgoingPayment));

    expect(find.text('Fee'), findsOneWidget);
  });

  testWidgets('shows the back chevron', (tester) async {
    await tester.pumpWidget(_buildPage(cubit, incomingPayment));

    expect(
      find.byWidgetPredicate(
        (widget) => widget is BullGlyph && widget.shape == BullGlyphShape.back,
      ),
      findsOneWidget,
    );
  });

  testWidgets('keeps sharing in the txid sheet and out of the top bar', (
    tester,
  ) async {
    final shared = <String>[];
    final payment = incomingPayment.copyWith(network: BitcoinNetwork.regtest);
    await tester.pumpWidget(
      _buildPage(
        cubit,
        payment,
        shareIdentifier: (_, value) async {
          shared.add(value);
          return const Ok(null);
        },
      ),
    );
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Share'), findsNothing);
    await tester.tap(find.text(bullShortIdentifier(payment.txid)));
    await tester.pumpAndSettle();
    expect(find.byType(BullIdentifierSheet), findsOneWidget);
    await tester.tap(find.text('SHARE'));
    expect(shared, [payment.txid]);
  });

  testWidgets('shows localized feedback when sharing fails', (tester) async {
    await tester.pumpWidget(
      _buildPage(
        cubit,
        incomingPayment,
        shareIdentifier: (_, _) async =>
            const Err(BullIdentifierShareUnavailable()),
      ),
    );
    await tester.tap(find.text(bullShortIdentifier(incomingPayment.txid)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SHARE'));
    await tester.pump();
    expect(find.text('Oops! Something went wrong'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('shows localized feedback when the explorer cannot open', (
    tester,
  ) async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

    final links = _Links();
    final txid = incomingPayment.txid;
    when(
      () => links.transaction(txid, network: BitcoinNetwork.mainnet),
    ).thenAnswer((_) async => Ok(Uri.https('explorer.example', '/tx/$txid')));
    await tester.pumpWidget(
      RepositoryProvider<MempoolLinks>.value(
        value: links,
        child: _buildPage(cubit, incomingPayment),
      ),
    );
    await tester.tap(find.text(bullShortIdentifier(txid)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(BullButton, 'VIEW IN EXPLORER'));
    await tester.pumpAndSettle();
    expect(find.text('Oops! Something went wrong'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('opens the full txid in an identifier sheet', (tester) async {
    await tester.pumpWidget(_buildPage(cubit, incomingPayment));

    await tester.tap(find.text(bullShortIdentifier(incomingPayment.txid)));
    await tester.pumpAndSettle();
    final sheet = tester.widget<BullIdentifierSheet>(
      find.byType(BullIdentifierSheet),
    );
    expect(sheet.value, incomingPayment.txid);
    expect(sheet.splitTransactionId, isTrue);
  });
  for (final network in [null, BitcoinNetwork.regtest, BitcoinNetwork.signet]) {
    testWidgets('unknown or unsupported $network has no explorer', (
      tester,
    ) async {
      final payment = _payment(
        txid: 'abcd' * 16,
        network: network,
        direction: SpPaymentDirection.receive,
        status: SpPaymentStatus.verified,
        amountSat: Sats.fromInt(5),
      );
      await tester.pumpWidget(_buildPage(cubit, payment));
      await tester.tap(find.text(bullShortIdentifier(payment.txid)));
      await tester.pumpAndSettle();
      expect(find.byType(SelectableText), findsOneWidget);
      expect(
        tester
            .widget<BullIdentifierSheet>(find.byType(BullIdentifierSheet))
            .onExplorer,
        isNull,
      );
    });
  }
  for (final network in [BitcoinNetwork.mainnet, BitcoinNetwork.testnet]) {
    testWidgets('copy and explorer keep the captured payment $network', (
      tester,
    ) async {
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
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        launcher,
        (_) async => true,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          launcher,
          null,
        ),
      );
      final links = _Links();
      final txid = 'abcd' * 16;
      final payment = _payment(
        network: network,
        txid: txid,
        direction: SpPaymentDirection.receive,
        status: SpPaymentStatus.verified,
        amountSat: Sats.fromInt(3),
      );
      final url = Uri.https(
        network == BitcoinNetwork.mainnet
            ? 'mainnet.example'
            : 'testnet.example',
        '/tx/$txid',
      );
      when(() => links.transaction(txid, network: network))
          .thenAnswer((_) async => Ok(url));
      await tester.pumpWidget(
        RepositoryProvider<MempoolLinks>.value(
          value: links,
          child: _buildPage(cubit, payment),
        ),
      );
      await tester.tap(find.text(bullShortIdentifier(txid)));
      await tester.pumpAndSettle();
      final sheetFinder = find.byType(BullIdentifierSheet);
      final sheet = tester.widget<BullIdentifierSheet>(sheetFinder);
      await tester.tap(
        find.widgetWithText(BullButton, sheet.copyLabel.toUpperCase()),
      );
      await tester.pumpAndSettle();
      // Let the copy-confirmation snack bar's auto-dismiss timer expire.
      await tester.pump(const Duration(seconds: 4));
      expect(copied, txid);
      final explorer = sheet.explorerLabel;
      expect(explorer, isNotNull);
      if (explorer == null) return;
      await tester.tap(find.widgetWithText(BullButton, explorer.toUpperCase()));
      await tester.pumpAndSettle();
      verify(() => links.transaction(txid, network: network)).called(1);
    });
  }
}
