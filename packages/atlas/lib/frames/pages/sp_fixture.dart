import 'package:bull_ui/pages.dart';

const spDemoBlindbit = 'https://blindbit.example.invalid';
const spDemoElectrum = 'ssl://electrum.example.invalid:50002';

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

SpBackendFieldData spDemoBackend({
  required String label,
  required String value,
  required void Function(String) onChanged,
}) => (
  label: label,
  value: value,
  status: SpBackendTestDisplay.connected,
  statusLabel: 'Connected',
  onChanged: onChanged,
  // The atlas never attempts a backend connection.
  onTest: () {},
);
