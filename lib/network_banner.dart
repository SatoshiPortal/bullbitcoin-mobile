import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart' show NetworkEnv;

/// Builds against the selected network immediately, including to and from
/// Regtest, whose stores and runtimes no longer require a process restart.
class AppliedNetworkBuilder extends StatelessWidget {
  const AppliedNetworkBuilder({
    required this.selected,
    required this.builder,
    super.key,
  });

  final NetworkEnv? selected;
  final Widget Function(BuildContext context, NetworkEnv? network) builder;

  @override
  Widget build(BuildContext context) => builder(context, selected);
}

/// Network banners replace the beta banner, not the content underneath it.
Widget networkBanner({
  required BuildContext context,
  required NetworkEnv? network,
  required bool beta,
  required Widget child,
}) {
  final message = switch (network) {
    NetworkEnv.testnet => 'SHRINCSNET',
    NetworkEnv.regtest => 'REGTEST',
    _ => beta ? 'BETA' : null,
  };
  if (message == null) return child;
  final banner = Banner(
    message: message,
    location: BannerLocation.topEnd,
    layoutDirection:
        network == NetworkEnv.testnet || network == NetworkEnv.regtest
        ? TextDirection.ltr
        : null,
    color: Theme.of(context).colorScheme.error,
    child: child,
  );
  if (network != NetworkEnv.testnet && network != NetworkEnv.regtest) {
    return banner;
  }
  return Semantics(container: true, label: message, child: banner);
}
