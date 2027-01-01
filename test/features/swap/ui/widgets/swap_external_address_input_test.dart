import 'dart:async';

import 'package:rust_bindings/rust_bindings.dart' show BullSdk;

import 'package:bull_ui/app_theme.dart';
import 'package:swap_feature/testing.dart';
import 'package:address_view/payment_destination.dart';
import 'package:bb_mobile/localizations.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullValueLink, bullUiLocalizationsDelegate;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart' show LiquidNetwork;
import 'package:secrets/secrets.dart' show WalletSigner;
import 'package:secrets/testing.dart' show walletRegistrationForTesting;

class _Transfer extends MockBloc<TransferEvent, TransferState>
    implements TransferBloc {}

class _ScannerObserver extends NavigatorObserver {
  MaterialPageRoute<void>? route;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && route is MaterialPageRoute<void>) {
      this.route = route;
    }
  }
}

Future<void> _pumpInput(
  WidgetTester tester,
  TransferBloc bloc, {
  NavigatorObserver? observer,
}) => tester.pumpWidget(
  BlocProvider<TransferBloc>.value(
    value: bloc,
    child: MaterialApp(
      theme: AppTheme.themeData(AppThemeType.light),
      locale: const Locale('en'),
      localizationsDelegates: [
        ...appLocalizationsDelegates,
        bullUiLocalizationsDelegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: [?observer],
      home: const Scaffold(body: SwapExternalAddressInput()),
    ),
  ),
);

void main() {
  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);
  testWidgets('offers a named 48 dp Scan action and no Paste button', (
    tester,
  ) async {
    final bloc = _Transfer();
    whenListen(
      bloc,
      const Stream<TransferState>.empty(),
      initialState: const TransferState(),
    );
    await _pumpInput(tester, bloc);

    final scan = find.byTooltip('Scan');
    expect(scan, findsOneWidget);
    expect(tester.getSize(scan).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(scan).height, greaterThanOrEqualTo(48));
    expect(find.byTooltip('Paste'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await bloc.close();
  });

  testWidgets('a recognised swap destination can still scan a replacement', (
    tester,
  ) async {
    const oldAddress = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
    const replacement = '1BitcoinEaterAddressDontSendf59kuE';
    final bloc = _Transfer();
    whenListen(
      bloc,
      const Stream<TransferState>.empty(),
      initialState: TransferState(
        fromWallet: SwapWallet(
          walletRegistrationForTesting(
            id: 'source',
            network: LiquidNetwork.mainnet,
            isDefault: false,
            signer: WalletSigner.local,
          ),
          null,
          false,
        ),
        externalAddress: oldAddress,
      ),
    );
    final observer = _ScannerObserver();
    await _pumpInput(tester, bloc, observer: observer);
    await tester.pumpAndSettle();
    expect(find.byType(BullValueLink), findsOneWidget);

    final scan = find.byTooltip('Scan');
    expect(scan, findsOneWidget);
    expect(tester.getSize(scan).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(scan).height, greaterThanOrEqualTo(48));
    await tester.tap(scan);

    final route = observer.route;
    expect(route, isNotNull);
    if (route == null) return;
    final scanner = route.builder(
      tester.element(find.byType(PaymentDestinationField)),
    ) as FullScreenScannerView;
    scanner.onScannedPaymentRequest(replacement);
    route.navigator?.pop();
    await tester.pumpAndSettle();

    verify(
      () => bloc.add(const TransferEvent.externalAddressChanged(replacement)),
    ).called(1);
    expect(
      tester.widget<BullValueLink>(find.byType(BullValueLink)).value,
      replacement,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await bloc.close();
  });

  testWidgets('native paste puts the clipboard text in the field', (
    tester,
  ) async {
    const pasted = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? <String, dynamic>{'text': pasted}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final bloc = _Transfer();
    whenListen(
      bloc,
      const Stream<TransferState>.empty(),
      initialState: const TransferState(),
    );
    await _pumpInput(tester, bloc);

    final editor = find.byType(EditableText);
    await tester.tap(editor);
    await tester.pump();
    await tester
        .state<EditableTextState>(editor)
        .pasteText(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();

    expect(tester.widget<EditableText>(editor).controller.text, pasted);
    verify(() => bloc.add(const TransferEvent.externalAddressChanged(pasted)))
        .called(1);
    await tester.pumpWidget(const SizedBox.shrink());
    await bloc.close();
  });

  testWidgets('retains the complete URI when the bloc normalizes it early', (
    tester,
  ) async {
    const address = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
    const raw = 'bitcoin:$address?amount=0.000025&label=Invoice';
    final states = StreamController<TransferState>();
    final bloc = _Transfer();
    whenListen(bloc, states.stream, initialState: const TransferState());
    await _pumpInput(tester, bloc);

    // Exercise the host boundary before the adapter's next validation frame:
    // the bloc may publish a normalized address as soon as it receives input.
    tester
        .widget<PaymentDestinationField>(find.byType(PaymentDestinationField))
        .onChanged(raw);
    states.add(const TransferState(externalAddress: address, amount: '2500'));
    await tester.pump();

    expect(
      tester
          .widget<PaymentDestinationField>(find.byType(PaymentDestinationField))
          .value,
      raw,
    );
    verify(() => bloc.add(const TransferEvent.externalAddressChanged(raw)))
        .called(1);

    // Later unrelated state emissions must not turn that URI into an address.
    states.add(const TransferState(externalAddress: address, amount: '2501'));
    await tester.pump();
    expect(
      tester
          .widget<PaymentDestinationField>(find.byType(PaymentDestinationField))
          .value,
      raw,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await states.close();
    await bloc.close();
  });
}
