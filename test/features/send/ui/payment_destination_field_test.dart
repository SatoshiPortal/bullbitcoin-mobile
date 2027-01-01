import 'package:address_view/routes.dart' show AddressViewLocalizations;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullValueLink, BullValueSheet, bullUiLocalizationsDelegates;
import 'package:address_view/payment_destination.dart';
import 'package:silent/localizations.dart' show SilentLocalizations;
import 'package:rust_bindings/rust_bindings.dart' show BullSdk;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _RouteObserver extends NavigatorObserver {
  Route<dynamic>? pushed;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) pushed = route;
  }
}

void main() {
  const address = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
  const uri = 'bitcoin:$address?amount=0.00002500';

  setUpAll(BullSdk.init);
  tearDownAll(BullSdk.dispose);

  Widget app({
    String value = '',
    required Set<PaymentDestinationType> acceptedTypes,
    required ValueChanged<String> onChanged,
    ValueChanged<PaymentDestination?>? onValidated,
    NavigatorObserver? observer,
  }) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.light),
    localizationsDelegates: const [
      ...bullUiLocalizationsDelegates,
      AddressViewLocalizations.delegate,
      SilentLocalizations.delegate,
    ],
    supportedLocales: AddressViewLocalizations.supportedLocales,
    navigatorObservers: [?observer],
    home: Scaffold(
      body: PaymentDestinationField(
        value: value,
        hint: 'Destination',
        acceptedTypes: acceptedTypes,
        onChanged: onChanged,
        onValidated: onValidated,
      ),
    ),
  );

  testWidgets('pasted invalid input remains editable', (tester) async {
    var changed = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': 'bitcoin:'} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      app(
        acceptedTypes: {PaymentDestinationType.bitcoin},
        onChanged: (value) => changed = value,
      ),
    );
    await tester.pump();
    expect(find.bySemanticsLabel('Paste'), findsNothing);
    final editor = find.byType(EditableText);
    await tester.tap(editor);
    await tester.pump();
    await tester
        .state<EditableTextState>(editor)
        .pasteText(SelectionChangedCause.toolbar);
    await tester.pumpAndSettle();
    expect(changed, 'bitcoin:');
    expect(find.text('Enter or scan a valid Bitcoin address.'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    // Append one character per edit so this is typing, not a keyboard paste.
    var typed = 'bitcoin:';
    for (final character in 'changed'.split('')) {
      typed += character;
      await tester.enterText(find.byType(TextField), typed);
    }
    expect(changed, 'bitcoin:', reason: 'typing is checked when left');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(changed, 'bitcoin:changed');
  });

  testWidgets('scanned Bitcoin is refused by a Lightning-only field', (
    tester,
  ) async {
    final observer = _RouteObserver();
    var changed = '';
    await tester.pumpWidget(
      app(
        acceptedTypes: {PaymentDestinationType.lightningAddress},
        onChanged: (value) => changed = value,
        observer: observer,
      ),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Scan'));
    final route = observer.pushed as MaterialPageRoute<void>;
    final scanner = route.builder(
      tester.element(find.byType(PaymentDestinationField)),
    ) as FullScreenScannerView;
    scanner.onScannedPaymentRequest(address);
    route.navigator?.pop();
    await tester.pumpAndSettle();
    expect(changed, address);
    expect(
      find.text('Enter or scan a valid Lightning address.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a recognised address has no separate address-type caption', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        value: address,
        acceptedTypes: {PaymentDestinationType.bitcoin},
        onChanged: (_) {},
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullValueLink>(find.byType(BullValueLink)).value,
      address,
    );
    expect(find.text('Bitcoin address'), findsNothing);
  });

  testWidgets('scanned BIP21 keeps its full URI and amount', (tester) async {
    final observer = _RouteObserver();
    var changed = '';
    PaymentDestination? validated;
    await tester.pumpWidget(
      app(
        acceptedTypes: {PaymentDestinationType.bitcoin},
        onChanged: (value) => changed = value,
        onValidated: (value) => validated = value,
        observer: observer,
      ),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Scan'));
    final route = observer.pushed as MaterialPageRoute<void>;
    final scanner = route.builder(
      tester.element(find.byType(PaymentDestinationField)),
    ) as FullScreenScannerView;
    scanner.onScannedPaymentRequest(uri);
    route.navigator?.pop();
    await tester.pumpAndSettle();
    expect(changed, uri);
    expect(validated?.raw, uri);
    expect(validated?.address, address);
    expect(validated?.amountSat, 2500);
    final link = find.byType(BullValueLink);
    expect(tester.widget<BullValueLink>(link).displayValue, address);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(
      tester.widget<BullValueSheet>(find.byType(BullValueSheet)).value,
      uri,
    );
    expect(
      find.text('Bitcoin address · 2,500 sats from the QR'),
      findsOneWidget,
    );
  });
}
