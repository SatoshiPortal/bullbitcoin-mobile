import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show Icon, Icons;

typedef SwapSettingAction = ({
  String title,
  String? detail,
  VoidCallback? onTap,
});

typedef SwapSettingToggle = ({
  String title,
  String detail,
  bool value,
  ValueChanged<bool>? onChanged,
});

typedef SwapSettingChoice = ({
  String title,
  List<String> options,
  int selectedIndex,
  ValueChanged<int>? onChanged,
});

class SwapsSettingsPage extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final String autoSwapHeading;
  final SwapSettingToggle? autoSwap;
  final SwapSettingAction? autoSwapEditor;
  final Widget? autoSwapStatus;
  final String routingHeading;
  final SwapSettingToggle fallback;
  final SwapSettingChoice? providerOverride;
  final SwapSettingAction? server;
  final String recoveryHeading;
  final SwapSettingAction recovery;

  const SwapsSettingsPage({
    super.key,
    required this.title,
    required this.onBack,
    required this.autoSwapHeading,
    this.autoSwap,
    this.autoSwapEditor,
    this.autoSwapStatus,
    required this.routingHeading,
    required this.fallback,
    this.providerOverride,
    this.server,
    required this.recoveryHeading,
    required this.recovery,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    body: Column(
      crossAxisAlignment: .stretch,
      children: [
        if (autoSwap != null || autoSwapStatus != null) ...[
          _SectionHeading(autoSwapHeading),
          if (autoSwap case final toggle?)
            _ToggleRow(icon: Icons.swap_vert, toggle: toggle),
          ?autoSwapStatus,
          if (autoSwapEditor case final editor?)
            _ActionRow(icon: Icons.tune, action: editor),
          const Gap(BullSpacing.lg),
        ],
        _SectionHeading(routingHeading),
        _ToggleRow(icon: Icons.alt_route, toggle: fallback),
        if (providerOverride case final override?)
          _ActionRow(
            icon: Icons.alt_route,
            action: (
              title: override.title,
              detail: override.options[override.selectedIndex],
              onTap: override.onChanged == null
                  ? null
                  : () => _pickProvider(context, override),
            ),
          ),
        if (server case final server?)
          _ActionRow(icon: Icons.dns_outlined, action: server),
        const Gap(BullSpacing.lg),
        _SectionHeading(recoveryHeading),
        _ActionRow(icon: Icons.restore, action: recovery),
      ],
    ),
  );

  Future<void> _pickProvider(
    BuildContext context,
    SwapSettingChoice choice,
  ) async {
    final index = await BullBottomSheet.show<int>(
      context: context,
      child: BullPickerSheet<int>(
        title: choice.title,
        options: List.generate(choice.options.length, (index) => index),
        isSelected: (index) => index == choice.selectedIndex,
        label: (index) => choice.options[index],
      ),
    );
    if (context.mounted && index != null && index != choice.selectedIndex) {
      choice.onChanged?.call(index);
    }
  }
}

class _SectionHeading extends StatelessWidget {
  final String label;

  const _SectionHeading(this.label);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
    child: Semantics(
      header: true,
      child: BullText(label, role: .label, color: context.bull.textMuted),
    ),
  );
}

class _ToggleRow extends StatelessWidget {
  final IconData icon;
  final SwapSettingToggle toggle;

  const _ToggleRow({required this.icon, required this.toggle});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: BullSpacing.xs),
    child: Row(
      children: [
        Icon(icon, size: BullSpacing.lg, color: context.bull.onSurface),
        const Gap(BullSpacing.md + BullSpacing.xxs),
        Expanded(
          child: Column(
            crossAxisAlignment: .start,
            children: [
              ExcludeSemantics(
                child: BullText(
                  toggle.title,
                  role: .body,
                  color: context.bull.onSurface,
                ),
              ),
              BullText(
                toggle.detail,
                role: .caption,
                color: context.bull.textMuted,
              ),
            ],
          ),
        ),
        const Gap(BullSpacing.xs),
        BullSwitch(
          semanticLabel: toggle.title,
          value: toggle.value,
          onChanged: toggle.onChanged,
        ),
      ],
    ),
  );
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final SwapSettingAction action;

  const _ActionRow({required this.icon, required this.action});

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: icon,
    title: action.title,
    subtitle: action.detail,
    onTap: action.onTap,
    contentPadding: EdgeInsets.zero,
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
