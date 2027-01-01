import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show ScriptType;

import 'signer_test_app.dart';

class _Calls {
  final List<String> log = [];
  ScriptType? picked;
}

BitBoxActionPage _page(
  _Calls calls, {
  BitBoxOperation operation = BitBoxOperation.signTransaction,
  BitBoxStage stage = BitBoxStage.initial,
  BitBoxProblem? problem,
  bool bluetooth = false,
  String? address,
  String? pairingCode,
}) => BitBoxActionPage(
  operation: operation,
  stage: stage,
  problem: problem,
  bluetooth: bluetooth,
  address: address,
  pairingCode: pairingCode,
  scriptType: ScriptType.bip84,
  onScriptTypeSelected: (type) => calls.picked = type,
  onBack: () => calls.log.add('back'),
  onStart: () => calls.log.add('start'),
  onRetry: () => calls.log.add('retry'),
  onOpenSettings: () => calls.log.add('settings'),
);

void main() {
  testWidgets('BitBox initial actions are named and reachable', (tester) async {
    final calls = _Calls();
    await mountSigner(tester, _page(calls));
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.text('CONNECT YOUR BITBOX DEVICE'), findsOneWidget);
    expect(
      find.text('Make sure your BitBox is unlocked and connected via USB.'),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Your BitBox Device')),
      matchesSemantics(label: 'Connect Your BitBox Device', isHeader: true),
    );
    await expectSignerTapTargets(tester);
    await tester.tap(find.bySemanticsLabel('Start Signing'));
    await tester.tap(find.byTooltip('Back'));
    expect(calls.log, ['start', 'back']);
  });

  testWidgets('BitBox import offers the two wallet types', (tester) async {
    final calls = _Calls();
    await mountSigner(
      tester,
      _page(calls, operation: BitBoxOperation.importWallet),
    );
    expect(find.text('SELECT WALLET TYPE'), findsOneWidget);
    expect(find.text('Segwit (BIP84)'), findsOneWidget);
    expect(find.text('Nested Segwit (BIP49)'), findsOneWidget);
    expect(find.text('Legacy (BIP44)'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('Nested Segwit (BIP49)')));
    expect(calls.picked, ScriptType.bip49);
    await tester.tap(find.bySemanticsLabel('Start Import'));
    expect(calls.log, ['start']);
  });

  testWidgets('BitBox shows no wallet type once started or when signing', (
    tester,
  ) async {
    final calls = _Calls();
    await mountSigner(tester, _page(calls));
    expect(find.text('SELECT WALLET TYPE'), findsNothing);
    await mountSigner(
      tester,
      _page(
        calls,
        operation: BitBoxOperation.importWallet,
        stage: BitBoxStage.scanning,
      ),
    );
    expect(find.text('SELECT WALLET TYPE'), findsNothing);
  });

  for (final (stage, operation, title, detail, busy) in [
    (
      BitBoxStage.scanning,
      BitBoxOperation.signTransaction,
      'Scanning for Devices',
      'Looking for your BitBox device…',
      true,
    ),
    (
      BitBoxStage.connecting,
      BitBoxOperation.signTransaction,
      'Connecting to BitBox',
      'Establishing secure connection…',
      true,
    ),
    (
      BitBoxStage.processing,
      BitBoxOperation.signTransaction,
      'Signing Transaction',
      'Please confirm the transaction on your BitBox device…',
      true,
    ),
    (
      BitBoxStage.processing,
      BitBoxOperation.importWallet,
      'Importing Wallet',
      'Setting up your watch-only wallet…',
      true,
    ),
    (
      BitBoxStage.password,
      BitBoxOperation.signTransaction,
      'Enter Password',
      'Please enter your password on the BitBox device to continue.',
      true,
    ),
    (
      BitBoxStage.success,
      BitBoxOperation.signTransaction,
      'Transaction Signed Successfully',
      'Your transaction has been signed successfully.',
      false,
    ),
  ]) {
    testWidgets('BitBox renders ${operation.name} ${stage.name}', (
      tester,
    ) async {
      await mountSigner(
        tester,
        _page(_Calls(), operation: operation, stage: stage),
      );
      expect(
        tester.getSemantics(find.text(title)),
        matchesSemantics(label: title, isLiveRegion: true),
      );
      expect(find.text(detail), findsOneWidget);
      expect(
        tester
            .widget<BullFadingLinearProgress>(
              find.byType(BullFadingLinearProgress),
            )
            .trigger,
        busy,
      );
      expect(find.bySemanticsLabel('Start Signing'), findsNothing);
      expect(find.bySemanticsLabel('Try Again'), findsNothing);
    });
  }

  testWidgets('BitBox shows the pairing code to compare', (tester) async {
    await mountSigner(
      tester,
      _page(_Calls(), stage: BitBoxStage.pairingCode, pairingCode: 'DEMO 0000'),
    );
    expect(find.text('Pairing Code'), findsOneWidget);
    expect(find.text('DEMO 0000'), findsOneWidget);
    expect(find.text('Waiting for confirmation on BitBox…'), findsOneWidget);
  });

  testWidgets('BitBox shows the address to verify in a read-only value link', (
    tester,
  ) async {
    await mountSigner(
      tester,
      _page(
        _Calls(),
        operation: BitBoxOperation.verifyAddress,
        stage: BitBoxStage.addressVerification,
        address: 'abcde',
      ),
    );
    expect(find.text('ADDRESS TO VERIFY:'), findsOneWidget);
    expect(find.text('abcde'), findsOneWidget);
    expect(
      find.text('Please verify this address on your BitBox device'),
      findsOneWidget,
    );
  });

  testWidgets('a refused permission offers Settings and Try Again', (
    tester,
  ) async {
    final calls = _Calls();
    await mountSigner(
      tester,
      _page(
        calls,
        stage: BitBoxStage.error,
        problem: BitBoxProblem.permissionDenied,
      ),
    );
    expect(find.text('Sign Transaction Failed'), findsOneWidget);
    expectFailedStatus(tester, 'Sign Transaction Failed');
    await tester.tap(find.bySemanticsLabel('Manage App Permissions'));
    await tester.tap(find.bySemanticsLabel('Try Again'));
    expect(calls.log, ['settings', 'retry']);
  });

  for (final (bluetooth, problem, text) in [
    (
      false,
      BitBoxProblem.noDevicesFound,
      'No BitBox devices found. Make sure your device is powered on and connected via USB.',
    ),
    (false, null, null),
    (false, BitBoxProblem.unexpected, 'Oops! Something went wrong'),
    (true, BitBoxProblem.noDevicesFound, null),
  ]) {
    testWidgets('BitBox words ${problem?.name ?? 'an unknown failure'} '
        '${bluetooth ? 'over Bluetooth' : 'over USB'}', (tester) async {
      await mountSigner(
        tester,
        _page(
          _Calls(),
          stage: BitBoxStage.error,
          problem: problem,
          bluetooth: bluetooth,
        ),
      );
      if (text != null) expect(find.text(text), findsOneWidget);
      expect(find.text('Sign Transaction Failed'), findsOneWidget);
      expectFailedStatus(tester, 'Sign Transaction Failed');
      expect(find.bySemanticsLabel('Try Again'), findsOneWidget);
      expect(find.bySemanticsLabel('Manage App Permissions'), findsNothing);
    });
  }

  testWidgets('BitBox help names the Bluetooth steps and closes in French', (
    tester,
  ) async {
    await mountSigner(
      tester,
      _page(_Calls(), bluetooth: true),
      locale: const Locale('fr'),
    );
    await tester.tap(find.byType(BullTextLink));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Fermer'), findsOneWidget);
    expect(
      tester.getSize(find.byTooltip('Fermer')).width,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(find.byTooltip('Fermer'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Fermer'), findsNothing);
  });
}
