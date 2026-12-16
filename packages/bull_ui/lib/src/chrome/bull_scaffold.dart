import 'package:bull_ui/src/theme/bull_theme.dart';
import 'package:material_ui/material_ui.dart';

/// A thin themed [Scaffold] that defaults to the injected [BullTheme.background].
class BullScaffold extends StatelessWidget {
  const BullScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset,
    this.backgroundColor,
  });

  /// Optional top bar (typically a [PreferredSizeWidget] or a sized box).
  final PreferredSizeWidget? appBar;

  /// The main content.
  final Widget body;

  /// Optional sticky bottom bar (e.g. a selection action bar).
  final Widget? bottomNavigationBar;

  /// Forwarded to [Scaffold.resizeToAvoidBottomInset].
  final bool? resizeToAvoidBottomInset;

  /// Overrides the theme's page background when supplied.
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor ?? context.bull.background,
      appBar: appBar,
      body: body,
      bottomNavigationBar: bottomNavigationBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
    );
  }
}
