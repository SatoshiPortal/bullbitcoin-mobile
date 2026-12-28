import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:overview/overview.dart';
import 'package:sync/sync.dart' show WalletKey;

void main() {
  testWidgets('Home alone emits the default Receive and Send destinations', (
    tester,
  ) async {
    final receives = <OverviewReceiveTarget?>[];
    final sends = <WalletKey?>[];
    await tester.pumpWidget(
      wrapWithTheme(
        OverviewWalletButtons.home(
          receiveLabel: 'Receive',
          sendLabel: 'Send',
          onReceive: receives.add,
          onSend: sends.add,
        ),
      ),
    );
    await tester.tap(find.text('RECEIVE'));
    await tester.tap(find.text('SEND'));
    expect(receives, [null]);
    expect(sends, [null]);
  });
}
