import 'package:bull_ark/ark_foreground_setup.dart';
import 'package:bull_ark/ark_ui.dart';
import 'package:bull_ui/bull_ui.dart' show BullButton;
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:secrets/secrets.dart';

import 'ark_information_widget_test.dart' show app;
import 'ark_operations_test.dart' show account;

class _FakeInventory implements WalletInventory {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'ArkSendEntryButton hides while sendingOff is true and restores on false',
    (tester) async {
      final sendingOff = ValueNotifier<bool>(true);
      addTearDown(sendingOff.dispose);
      var tapped = 0;
      await tester.pumpWidget(
        app(
          ArkSendEntryButton(
            account: account(),
            onPressed: () => tapped++,
            sendingOff: sendingOff,
          ),
        ),
      );
      expect(find.byType(BullButton), findsNothing);
      sendingOff.value = false;
      await tester.pump();
      expect(find.byType(BullButton), findsOneWidget);
      await tester.tap(find.byType(BullButton));
      expect(tapped, 1);
    },
  );

  testWidgets(
    'ArkSendEntryButton reads sendingOff from ArkForegroundHost when omitted',
    (tester) async {
      final sendingOff = ValueNotifier<bool>(true);
      addTearDown(sendingOff.dispose);
      final host = ArkForegroundHost(
        GetIt.instance,
        arkUrl: Uri.parse('https://ark.example'),
        primaryEsploraUrl: Uri.parse('https://chain.example'),
        initializeNew: false,
        boardFunding: () => throw UnimplementedError(),
        inventory: _FakeInventory(),
        services: ArkAppServices(sendingOff: sendingOff),
      );
      GetIt.instance.registerSingleton<ArkForegroundHost>(host);
      addTearDown(() async {
        await GetIt.instance.unregister<ArkForegroundHost>();
        await host.close();
      });

      await tester.pumpWidget(
        app(ArkSendEntryButton(account: account(), onPressed: () {})),
      );
      expect(find.byType(BullButton), findsNothing);
      sendingOff.value = false;
      await tester.pump();
      expect(find.byType(BullButton), findsOneWidget);
    },
  );
}
