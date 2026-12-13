import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';

/// Shared page frame with top bar, semantic heading, and optional footer bar.
class PostApocalypseScaffold extends StatelessWidget {
  const PostApocalypseScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actionIcon,
    this.actionTooltip,
    this.onAction,
    this.bottomNavigationBar,
  });

  final String title;
  final Widget body;
  final IconData? actionIcon;
  final String? actionTooltip;
  final VoidCallback? onAction;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) => BullScaffold(
    backgroundColor: context.bull.background,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(
              top: BullSpacing.lg,
              bottom: BullSpacing.sm,
            ),
            child: BullTopBar(
              title: title,
              titleWidget: Semantics(
                header: true,
                child: BullText(title, role: BullTextRole.subtitle),
              ),
              onBack: context.canPop() ? () => context.pop() : null,
              actionIcon: actionIcon,
              actionTooltip: actionTooltip,
              onAction: onAction,
            ),
          ),
          Expanded(child: body),
        ],
      ),
    ),
    bottomNavigationBar: bottomNavigationBar,
  );
}

/// Wraps [apocalypseLocalizationsDelegate] around [ApocalypseModeSwitch].
class PostApocalypseSettingsBody extends StatelessWidget {
  const PostApocalypseSettingsBody({super.key, required this.apocalypse});
  final Apocalypse apocalypse;

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    delegates: const [apocalypseLocalizationsDelegate],
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: ApocalypseModeSwitch(apocalypse: apocalypse),
    ),
  );
}

/// Centered error text styled with the theme's error colour.
class PostApocalypseErrorText extends StatelessWidget {
  const PostApocalypseErrorText(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => BullText(
    message,
    style: context.bullType.body.copyWith(color: context.bull.error),
    textAlign: .center,
  );
}
