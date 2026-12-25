import 'package:bull_ui/bull_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show Icon, Icons;
import 'package:primitives/primitives.dart' show FormatAmount;

import '../generated/l10n/swap_localizations.dart';

typedef SwapSettingToggleData = ({bool value, ValueChanged<bool>? onChanged});

typedef SwapAutoSwapEditorData = ({
  int triggerBalanceSats,
  int targetBalanceSats,
  double feePercent,
  String? walletName,
  VoidCallback? onTap,
});

typedef SwapProviderOverrideData = ({
  int selectedIndex,
  ValueChanged<int>? onChanged,
});

typedef SwapServerSettingData = ({String? customHost, VoidCallback? onTap});

typedef SwapZeroConfData = ({
  SwapSettingToggleData liquid,
  SwapSettingToggleData bitcoin,
});

class SwapsSettingsPage extends StatelessWidget {
  final VoidCallback onBack;
  final SwapSettingToggleData? autoSwap;
  final SwapAutoSwapEditorData? autoSwapEditor;
  final Widget? autoSwapStatus;
  final SwapSettingToggleData fallback;
  final SwapProviderOverrideData? providerOverride;
  final SwapServerSettingData? server;
  final SwapZeroConfData? zeroConf;
  final VoidCallback onRecover;

  const SwapsSettingsPage({
    super.key,
    required this.onBack,
    this.autoSwap,
    this.autoSwapEditor,
    this.autoSwapStatus,
    required this.fallback,
    this.providerOverride,
    this.server,
    this.zeroConf,
    required this.onRecover,
  });

  @override
  Widget build(BuildContext context) {
    final copy = SwapLocalizations.of(context);
    return BullPageShell(
      title: copy.swapSettingsTitle,
      onBack: onBack,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (autoSwap != null || autoSwapStatus != null) ...[
            _SectionHeading(copy.swapSettingsAutoSwap),
            if (autoSwap case final toggle?)
              _ToggleRow(
                icon: Icons.swap_vert,
                title: copy.swapSettingsAutoSwap,
                detail: copy.swapSettingsAutoSwapDescription,
                value: toggle.value,
                onChanged: toggle.onChanged,
              ),
            ?autoSwapStatus,
            if (autoSwapEditor case final editor?)
              _ActionRow(
                icon: Icons.tune,
                title: copy.autoswapSettingsTitle,
                detail: copy.swapSettingsAutoSwapSummary(
                  FormatAmount.sats(editor.triggerBalanceSats),
                  FormatAmount.sats(editor.targetBalanceSats),
                  (NumberFormat.percentPattern(
                    copy.localeName,
                  )..maximumFractionDigits = 2).format(editor.feePercent / 100),
                  editor.walletName ?? copy.autoswapRecipientWalletPlaceholder,
                ),
                onTap: editor.onTap,
              ),
            const Gap(BullSpacing.lg),
          ],
          _SectionHeading(copy.swapSettingsRouting),
          _ToggleRow(
            icon: Icons.alt_route,
            title: copy.swapSettingsExchangeFallbackLabel,
            detail: copy.swapSettingsExchangeFallbackDescription,
            value: fallback.value,
            onChanged: fallback.onChanged,
          ),
          if (providerOverride case final override?)
            _ActionRow(
              icon: Icons.alt_route,
              title: copy.swapSettingsProviderOverride,
              detail: [
                copy.swapSettingsRouteOverrideAuto,
                copy.swapSettingsRouteOverrideBoltzOnly,
                copy.swapSettingsRouteOverrideExchangeOnly,
              ][override.selectedIndex],
              onTap: override.onChanged == null
                  ? null
                  : () => _pickProvider(
                      context,
                      title: copy.swapSettingsProviderOverride,
                      options: [
                        copy.swapSettingsRouteOverrideAuto,
                        copy.swapSettingsRouteOverrideBoltzOnly,
                        copy.swapSettingsRouteOverrideExchangeOnly,
                      ],
                      selectedIndex: override.selectedIndex,
                      onChanged: override.onChanged,
                    ),
            ),
          if (server case final server?)
            _ActionRow(
              icon: Icons.dns_outlined,
              title: copy.swapServerTitle,
              detail: server.customHost ?? copy.swapServerDefault,
              onTap: server.onTap,
            ),
          const Gap(BullSpacing.lg),
          if (zeroConf case final zeroConf?) ...[
            _SectionHeading(copy.swapSettingsZeroConfHeading),
            _ToggleRow(
              icon: Icons.bolt_outlined,
              title: copy.swapSettingsZeroConfLiquidLabel,
              detail: copy.swapSettingsZeroConfLiquidDescription,
              value: zeroConf.liquid.value,
              onChanged: zeroConf.liquid.onChanged,
            ),
            _ToggleRow(
              icon: Icons.bolt_outlined,
              title: copy.swapSettingsZeroConfBitcoinLabel,
              detail: copy.swapSettingsZeroConfBitcoinDescription,
              value: zeroConf.bitcoin.value,
              onChanged: zeroConf.bitcoin.onChanged,
            ),
            const Gap(BullSpacing.lg),
          ],
          _SectionHeading(copy.swapSettingsRecovery),
          _ActionRow(
            icon: Icons.restore,
            title: copy.swapSettingsRecover,
            detail: null,
            onTap: onRecover,
          ),
        ],
      ),
    );
  }

  Future<void> _pickProvider(
    BuildContext context, {
    required String title,
    required List<String> options,
    required int selectedIndex,
    required ValueChanged<int>? onChanged,
  }) async {
    final index = await BullBottomSheet.show<int>(
      context: context,
      child: BullPickerSheet<int>(
        title: title,
        options: List.generate(options.length, (index) => index),
        isSelected: (index) => index == selectedIndex,
        label: (index) => options[index],
      ),
    );
    if (context.mounted && index != null && index != selectedIndex) {
      onChanged?.call(index);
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
  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _ToggleRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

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
                  title,
                  role: .body,
                  color: context.bull.onSurface,
                ),
              ),
              BullText(detail, role: .caption, color: context.bull.textMuted),
            ],
          ),
        ),
        const Gap(BullSpacing.xs),
        BullSwitch(semanticLabel: title, value: value, onChanged: onChanged),
      ],
    ),
  );
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? detail;
  final VoidCallback? onTap;

  const _ActionRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: icon,
    title: title,
    subtitle: detail,
    onTap: onTap,
    contentPadding: EdgeInsets.zero,
  );
}
