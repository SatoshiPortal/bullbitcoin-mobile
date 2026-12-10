import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ark_test_app.dart';

void main() {
  testWidgets('a signed recovery displays its facts and reports confirmation', (
    tester,
  ) async {
    var actions = 0;
    await mountArk(
      tester,
      ArkClaimRecoveryView(
        data: const ArkClaimRecoveryData(
          rows: [
            ArkInformationRowData(
              label: 'Claim txid',
              displayValue: 'atlas-claim',
            ),
          ],
          loading: false,
          failure: null,
          outcome: null,
        ),
        copy: const ArkClaimRecoveryCopy(
          signedClaimRecovery: 'Signed claim recovery',
          reannounceSignedClaim: 'Reannounce claim',
          refresh: 'Refresh',
          copied: 'Copied',
        ),
        onBack: () {},
        onRefresh: () {},
        onConfirm: () => actions++,
      ),
    );
    expect(find.text('atlas-claim'), findsOneWidget);
    expect(find.bySemanticsLabel('Reannounce claim'), findsOneWidget);
    await tester.tap(find.text('Reannounce claim'));
    expect(actions, 1);
  });
}
