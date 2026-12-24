import 'package:material_ui/material_ui.dart';

/// Hosts the wallet tab with its header drawn beneath the app bar.
class WalletHomeScaffold extends StatelessWidget {
  const WalletHomeScaffold({
    super.key,
    required this.appBar,
    required this.body,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    appBar: appBar,
    extendBodyBehindAppBar: true,
    body: body,
  );
}
