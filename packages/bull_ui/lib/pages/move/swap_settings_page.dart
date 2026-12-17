import 'package:bull_ui/bull_ui.dart';

class SwapSettingsPage extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final String fallbackLabel;
  final String fallbackDescription;
  final bool fallbackEnabled;
  final ValueChanged<bool>? onFallbackChanged;
  final ({String title, String host, VoidCallback? onEdit, Widget test})?
  server;
  final ({String title, Widget selector})? routeOverride;

  const SwapSettingsPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.fallbackLabel,
    required this.fallbackDescription,
    required this.fallbackEnabled,
    this.onFallbackChanged,
    this.server,
    this.routeOverride,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          BullTopBar(title: title, onBack: onBack),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ExcludeSemantics(
                        child: BullText(
                          fallbackLabel,
                          style: context.bullType.body.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                          color: context.bull.text,
                        ),
                      ),
                    ),
                    MergeSemantics(
                      child: Semantics(
                        label: fallbackLabel,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 48,
                            minWidth: 48,
                          ),
                          child: BullSwitch(
                            value: fallbackEnabled,
                            onChanged: onFallbackChanged,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const Gap(8),
                BullText(
                  fallbackDescription,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                  color: context.bull.textMuted,
                ),
                const Gap(24),
                if (server case final server?) ...[
                  BullBorderedTile(
                    onTap: server.onEdit,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: .start,
                            children: [
                              BullText(
                                server.title,
                                style: context.bullType.body.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                                color: context.bull.text,
                              ),
                              const Gap(2),
                              BullText(
                                server.host,
                                style: context.bullType.label.copyWith(
                                  fontWeight: FontWeight.w400,
                                ),
                                color: context.bull.textMuted,
                              ),
                            ],
                          ),
                        ),
                        BullIcon(
                          BullIcons.chevronRight,
                          color: context.bull.textMuted,
                          size: 22,
                        ),
                      ],
                    ),
                  ),
                  const Gap(12),
                  server.test,
                ],
                if (routeOverride case final override?) ...[
                  const Gap(32),
                  BullText(
                    override.title,
                    style: context.bullType.label,
                    color: context.bull.text,
                  ),
                  const Gap(12),
                  override.selector,
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class SwapServerTestContent extends StatelessWidget {
  final String label;
  final String host;
  final bool testing;
  final VoidCallback? onTest;
  final ({bool answered, String title, String detail})? outcome;

  const SwapServerTestContent({
    super.key,
    required this.label,
    required this.host,
    required this.testing,
    required this.onTest,
    required this.outcome,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: .stretch,
    children: [
      BullButton.secondary(label: label, onPressed: onTest),
      if (testing) ...[
        const Gap(16),
        BullAsyncStatus.progress(
          label: host,
          color: context.bull.textMuted,
          textStyle: context.bullType.label,
        ),
      ],
      if (outcome case final outcome?) ...[
        const Gap(16),
        _outcome(context, outcome.answered, outcome.title, outcome.detail),
      ],
    ],
  );

  Widget _outcome(
    BuildContext context,
    bool answered,
    String title,
    String detail,
  ) {
    final color = answered ? context.bull.success : context.bull.error;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: .start,
        children: [
          BullIcon(
            answered ? BullIcons.checkCircle : BullIcons.errorOutline,
            color: color,
            size: 24,
          ),
          const Gap(12),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              children: [
                BullText(
                  title,
                  style: context.bullType.body.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
                  color: color,
                ),
                const Gap(2),
                BullText(
                  detail,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                  color: context.bull.text,
                ),
                const Gap(2),
                BullText(
                  host,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w400,
                  ),
                  color: context.bull.textMuted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
