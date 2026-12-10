import 'package:bull_ui/pages.dart';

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
