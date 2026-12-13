import '../widgets/tor_proxy_widget.dart';

import 'package:bull_ui/bull_ui.dart';

/// Reusable Tor configuration owned by the Tor feature.
///
/// Consumers embed this panel through the public surface instead of importing
/// Tor presentation internals.
final class TorSettingsPanel extends StatelessWidget {
  const TorSettingsPanel({super.key});

  @override
  Widget build(BuildContext context) => const TorProxyWidget();
}
