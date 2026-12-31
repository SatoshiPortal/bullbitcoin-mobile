import 'dart:ui' show Tristate;

import 'package:bull_ui/bull_ui.dart';
import 'package:signers_pages/signers_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show ScriptType;

import 'signer_test_app.dart';

class _Calls {
  final List<String> log = [];
  ScriptType? picked;
}

LedgerActionPage _page(
  _Calls calls, {
  LedgerOperation operation = LedgerOperation.importWallet,
  LedgerStage stage = LedgerStage.initial,
  LedgerTransport transport = LedgerTransport.androidBluetoothOrUsb,
  LedgerProblem? problem,
  String? deviceName,
  String? address,
}) => LedgerActionPage(
  operation: operation,
  stage: stage,
  transport: transport,
  problem: problem,
  deviceName: deviceName,
  address: address,
  scriptType: ScriptType.bip84,
  onScriptTypeSelected: (type) => calls.picked = type,
  onBack: () => calls.log.add('back'),
  onStart: () => calls.log.add('start'),
  onRetry: () => calls.log.add('retry'),
  onOpenSettings: () => calls.log.add('settings'),
);

void main() {
  testWidgets('Ledger initial actions and wallet type have accessible names', (
    tester,
  ) async {
    final calls = _Calls();
    await mountSigner(tester, _page(calls));
    expect(
      tester.getSemantics(find.bySemanticsLabel('Connect Your Ledger Device')),
      matchesSemantics(label: 'Connect Your Ledger Device', isHeader: true),
    );
    expect(find.byType(BullFadingLinearProgress), findsNothing);
    final segwit = tester
        .getSemantics(find.byKey(const ValueKey('Segwit (BIP84)')))
        .getSemanticsData();
    final legacy = tester
        .getSemantics(find.byKey(const ValueKey('Legacy (BIP44)')))
        .getSemanticsData();
    expect(segwit.flagsCollection.isSelected, Tristate.isTrue);
    expect(legacy.flagsCollection.isSelected, Tristate.isFalse);
    await expectSignerTapTargets(tester);
    await tester.tap(find.byKey(const ValueKey('Legacy (BIP44)')));
    await tester.tap(find.bySemanticsLabel('Start Import'));
    await tester.tap(find.byTooltip('Back'));
    expect(calls.log, ['start', 'back']);
    expect(calls.picked, ScriptType.bip44);
  });

  for (final (transport, text) in [
    (
      LedgerTransport.ios,
      'Make sure your Ledger is unlocked with the Bitcoin app opened and Bluetooth enabled.',
    ),
    (
      LedgerTransport.androidBluetoothOrUsb,
      'Make sure your Ledger is unlocked with the Bitcoin app opened and Bluetooth enabled.',
    ),
    (
      LedgerTransport.androidUsb,
      'Make sure your Ledger is unlocked with the Bitcoin app opened and connect it via USB.',
    ),
  ]) {
    testWidgets('Ledger words its instructions for ${transport.name}', (
      tester,
    ) async {
      await mountSigner(tester, _page(_Calls(), transport: transport));
      expect(find.text(text), findsOneWidget);
    });
  }

  for (final (stage, operation, deviceName, title, detail, busy) in [
    (
      LedgerStage.scanning,
      LedgerOperation.signTransaction,
      null,
      'Scanning for Devices',
      'Looking for Ledger devices nearby…',
      true,
    ),
    (
      LedgerStage.connecting,
      LedgerOperation.signTransaction,
      'Nano X',
      'Connecting to Nano X',
      'Establishing secure connection…',
      true,
    ),
    (
      LedgerStage.processing,
      LedgerOperation.verifyAddress,
      null,
      'Showing address on Ledger…',
      'Please confirm the address on your Ledger device.',
      true,
    ),
    (
      LedgerStage.success,
      LedgerOperation.importWallet,
      null,
      'Wallet Imported Successfully',
      'Your Ledger wallet has been imported successfully.',
      false,
    ),
  ]) {
    testWidgets('Ledger renders ${operation.name} ${stage.name}', (
      tester,
    ) async {
      await mountSigner(
        tester,
        _page(
          _Calls(),
          operation: operation,
          stage: stage,
          deviceName: deviceName,
        ),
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
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(find.bySemanticsLabel('Try Again'), findsNothing);
    });
  }

  testWidgets('Ledger shows the address to verify in a read-only value link', (
    tester,
  ) async {
    await mountSigner(
      tester,
      _page(
        _Calls(),
        operation: LedgerOperation.verifyAddress,
        stage: LedgerStage.processing,
        address: 'abcde',
      ),
    );
    expect(find.text('ADDRESS TO VERIFY:'), findsOneWidget);
    expect(find.text('abcde'), findsOneWidget);
  });

  testWidgets('a failed operation offers Try Again and the reason', (
    tester,
  ) async {
    final calls = _Calls();
    await mountSigner(
      tester,
      _page(
        calls,
        operation: LedgerOperation.verifyAddress,
        stage: LedgerStage.error,
        problem: LedgerProblem.rejectedByUser,
      ),
    );
    expect(find.text('Verify Address on Ledger Failed'), findsOneWidget);
    expectFailedStatus(tester, 'Verify Address on Ledger Failed');
    expect(find.byType(BullNotice), findsNothing);
    await tester.tap(find.bySemanticsLabel('Try Again'));
    expect(calls.log, ['retry']);
  });

  testWidgets('a refused permission puts Settings first and a notice', (
    tester,
  ) async {
    final calls = _Calls();
    await mountSigner(
      tester,
      _page(
        calls,
        stage: LedgerStage.error,
        problem: LedgerProblem.permissionDenied,
      ),
    );
    expect(find.byType(BullNotice), findsOneWidget);
    expect(find.byType(BullFadingLinearProgress), findsNothing);
    final settings = find.bySemanticsLabel('Manage App Permissions');
    final retry = find.bySemanticsLabel('Try Again');
    expect(
      tester.getTopLeft(settings).dy,
      lessThan(tester.getTopLeft(retry).dy),
    );
    await tester.tap(settings);
    await tester.tap(retry);
    expect(calls.log, ['settings', 'retry']);
  });

  testWidgets('Bluetooth off is a notice, not a failed operation', (
    tester,
  ) async {
    await mountSigner(
      tester,
      _page(
        _Calls(),
        stage: LedgerStage.error,
        problem: LedgerProblem.bluetoothUnavailable,
      ),
    );
    expect(
      find.text('Bluetooth is unavailable. Turn on Bluetooth and try again.'),
      findsOneWidget,
    );
    expect(find.byType(BullNotice), findsOneWidget);
    expect(find.bySemanticsLabel('Manage App Permissions'), findsNothing);
  });

  testWidgets('Ledger help closes with its localized 48 dp tooltip', (
    tester,
  ) async {
    await mountSigner(tester, _page(_Calls()), locale: const Locale('fr'));
    await tester.tap(find.byType(BullTextLink));
    await tester.pumpAndSettle();
    final close = find.byTooltip('Fermer');
    expect(close, findsOneWidget);
    expect(tester.getSize(close).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Fermer'), findsNothing);
  });
}
