import 'package:silent/src/domain/entities/sp_coin.dart';
import 'package:silent/src/domain/silent_failure.dart';
import 'package:silent/src/domain/entities/sp_notification.dart';
import 'package:silent/src/presentation/sp_notification_console_text.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';

void main() {
  group('SpNotificationConsoleText', () {
    test('scan lifecycle variants', () {
      expect(const SpScanStarted(1, 9).consoleText, 'ScanStarted 1 -> 9');
      expect(
        const SpScanReceiveProgress(5, 9).consoleText,
        'ScanReceiveProgress 5 / 9',
      );
      expect(
        const SpScanSpendProgress(3, 9).consoleText,
        'ScanSpendProgress 3 / 9',
      );
      expect(const SpScanCompleted().consoleText, 'ScanCompleted');
      expect(const SpScanStopped().consoleText, 'ScanStopped');
      expect(
        const SpScanFailed(SilentUnexpected('boom')).consoleText,
        'ScanFailed: boom',
      );
    });

    test('coin variants', () {
      expect(
        SpNewOutput('ab:0', Sats.fromInt(1000)).consoleText,
        'NewOutput ab:0 1000sat',
      );
      expect(const SpOutputSpent('ab:0').consoleText, 'OutputSpent ab:0');
    });

    test('chain variants', () {
      expect(
        const SpElectrumDisconnected().consoleText,
        'ElectrumDisconnected',
      );
      expect(const SpReorg(840000).consoleText, 'Reorg from 840000');
      expect(
        const SpHeaderCheckpointMismatch().consoleText,
        'HeaderCheckpointMismatch',
      );
      expect(const SpElectrumConnected().consoleText, 'ElectrumConnected');
      expect(
        const SpValidationFailed(
          SpValidationFailureKind.spOutput,
          'abcdef:1',
        ).consoleText,
        'ValidationFailed spOutput abcdef:1',
      );
    });

    test('electrum tx shows kind, txid, amount and height', () {
      expect(
        SpElectrumTx(
          kind: SpCoinSource.taproot,
          txid: 'deadbeef',
          amountSat: Sats.fromInt(2500),
          height: 210,
        ).consoleText,
        'ElectrumTx taproot deadbeef 2500sat @210',
      );
      expect(
        SpElectrumTx(
          kind: SpCoinSource.segwit,
          txid: 'cafe',
          amountSat: Sats.fromInt(1),
        ).consoleText,
        'ElectrumTx segwit cafe 1sat',
      );
    });
  });
}
