import 'package:bull_ui/pages.dart';

const spDemoBlindbit = 'https://blindbit.example.invalid';
const spDemoElectrum = 'ssl://electrum.example.invalid:50002';

// Silent's mainnet activation minimum, and the same calendar offsets as
// scan_start_ticks.dart (144 blocks per day).
const spDemoMinBirthday = 709632;
const spDemoTip = 970000;
const spDemoLastScanned = spDemoTip - 48;
const spDemoScanAge = Duration(minutes: (spDemoTip - spDemoLastScanned) * 10);
const _blocksPerDay = 144;

final List<SpScanHeightTick> spDemoScanTicks = List.unmodifiable([
  (height: spDemoMinBirthday, label: 'Earliest'),
  (height: spDemoTip - 365 * _blocksPerDay, label: '1 year'),
  for (var months = 6; months >= 1; months--)
    (
      height: spDemoTip - months * 30 * _blocksPerDay,
      label: '$months ${months == 1 ? 'month' : 'months'}',
    ),
  for (var weeks = 3; weeks >= 1; weeks--)
    (
      height: spDemoTip - weeks * 7 * _blocksPerDay,
      label: '$weeks ${weeks == 1 ? 'week' : 'weeks'}',
    ),
]);

// Public demo strings only, with intentionally invalid checksums.
const spDemoReusableAddress =
    'sp1qqdpels3srq45dlezqvk20t3dlueftry6p5thc7msjm0s6jm3g84jzq5rxzzunfck6d45va2jcqxk429agt3e4klf3vzmcgp3zqthryhhqgnz4k3q';
const spDemoTaprootAddresses = [
  'bc1p0e9sutev5p0whwkdqdzy6gw03m6g66zuullc4erh80u7qezneskq9pj5nq',
  'bc1p0e9sutev5p0whwkdqdzy6gw03m6g66zuullc4erh80u7qezneskq9pj5np',
];

const spDemoTxId =
    '00000000000000000000000000000000'
    '0000000000000000000000000000dead';

typedef SpDemoPayment = ({String id, int sats, int height, Duration? age});

const List<SpDemoPayment> spDemoPayments = [
  (
    id: '000000000000000000000000000000000000000000000000000000000000beef',
    sats: 16000,
    height: spDemoLastScanned,
    age: null,
  ),
  (
    id: spDemoTxId,
    sats: 42000,
    height: spDemoLastScanned - 12,
    age: Duration(hours: 2),
  ),
];

List<SpDemoPayment> spDemoScannedPayments({required bool hasScanned}) =>
    hasScanned ? spDemoPayments : const [];

DateTime? spDemoPaymentDate(SpDemoPayment payment, DateTime clock) =>
    switch (payment.age) {
      final age? => clock.subtract(age),
      null => null,
    };

// Mainnet checkpoint and initial-sync status from Silent's header validator.
const spDemoHeaderCheckpoint = 969696;
const spDemoHeaderCurrent = 969957;
const spDemoHeaderProgress =
    (spDemoHeaderCurrent - spDemoHeaderCheckpoint) /
    (spDemoTip - spDemoHeaderCheckpoint);
const spDemoHeaderStatus = 'Syncing headers';
const spDemoHeaderProgressLabel = 'Block $spDemoHeaderCurrent / $spDemoTip';
final spDemoHeaderPercent = '${(spDemoHeaderProgress * 100).round()}%';

final class SpDemoBackend {
  final String label;
  final String _demoUrl;
  String _value;
  SpBackendTestDisplay _status = SpBackendTestDisplay.connected;

  SpDemoBackend(this.label, String demoUrl)
    : _demoUrl = demoUrl,
      _value = demoUrl;

  bool get connected => _status == SpBackendTestDisplay.connected;

  SpServerRowData get row =>
      (label: label, url: _value, status: _status, statusLabel: _statusLabel);

  String get _statusLabel => switch (_status) {
    SpBackendTestDisplay.connected => 'Connected',
    SpBackendTestDisplay.failed => 'Connection failed',
    _ => '',
  };

  SpBackendFieldData field(void Function(void Function()) update) => (
    label: label,
    value: _value,
    status: _status,
    statusLabel: _statusLabel,
    onChanged: (value) => update(() {
      _value = value;
      _status = SpBackendTestDisplay.untested;
    }),
    // The Atlas recognizes its synthetic endpoint only; it never connects.
    onTest: () => update(() {
      _status = _value.trim() == _demoUrl
          ? SpBackendTestDisplay.connected
          : SpBackendTestDisplay.failed;
    }),
  );
}
