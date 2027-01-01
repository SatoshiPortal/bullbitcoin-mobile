import '../generated/l10n/silent_localizations.dart' show SilentLocalizations;

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

class SpBackendSubmit extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const SpBackendSubmit({
    super.key,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) =>
      BullButton.primary(label: label, onPressed: onPressed);
}

enum SpBackendTestDisplay { untested, testing, connected, failed }

enum SpServerKind { blindbit, electrum }

typedef SpServerRowData = ({
  SpServerKind kind,
  String url,
  SpBackendTestDisplay status,
});

/// The Blindbit and Electrum servers as read rows (prototype `sp-setup`
/// "Server"): the URL under its label, with the connection test's result as a
/// pill. Tapping a row opens the server sheet where they are edited.
class SpServerRows extends StatelessWidget {
  final List<SpServerRowData> servers;
  final VoidCallback? onTap;

  const SpServerRows({super.key, required this.servers, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final loc = SilentLocalizations.of(context);
    return BullListGroup(
      children: [for (final server in servers) _row(context, loc, server)],
    );
  }

  Widget _row(
    BuildContext context,
    SilentLocalizations loc,
    SpServerRowData server,
  ) {
    final colors = context.bull;
    final type = context.bullType;
    final label = switch (server.kind) {
      SpServerKind.blindbit => loc.silentBlindbitUrlLabel,
      SpServerKind.electrum => loc.silentElectrumUrlLabel,
    };
    final statusLabel = switch (server.status) {
      SpBackendTestDisplay.untested => '',
      SpBackendTestDisplay.testing => loc.silentTestingConnection,
      SpBackendTestDisplay.connected => loc.silentConnected,
      SpBackendTestDisplay.failed => loc.silentConnectionFailed,
    };
    final pill = spServerStatusPill(context, server.status, statusLabel);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: BullSizes.row),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: BullSpacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: BullSpacing.xs,
                    runSpacing: BullSpacing.xxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        label,
                        style: type.caption.copyWith(color: colors.textMuted),
                      ),
                      ?pill,
                    ],
                  ),
                  const Gap(BullSpacing.xxs),
                  Text(
                    server.url,
                    style: type.mono.copyWith(color: colors.text),
                  ),
                ],
              ),
            ),
            if (onTap != null) ...[
              const Gap(BullSpacing.xs),
              BullGlyph(
                BullGlyphShape.chevronRight,
                size: 20,
                color: colors.textMuted,
              ),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: onTap != null,
      label: [
        label,
        server.url,
        if (statusLabel.isNotEmpty) statusLabel,
      ].join(', '),
      hint: onTap == null ? null : loc.silentSettingsBackendConfig,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(onTap: onTap, child: content),
      ),
    );
  }
}

/// The connection test's result as a pill (prototype `.pill`), or null while
/// the server is untested.
Widget? spServerStatusPill(
  BuildContext context,
  SpBackendTestDisplay status,
  String label,
) {
  final colors = context.bull;
  final (background, foreground) = switch (status) {
    SpBackendTestDisplay.untested => (null, null),
    SpBackendTestDisplay.testing => (
      colors.surfaceContainerHighest,
      colors.textSecondary,
    ),
    SpBackendTestDisplay.connected => (colors.successContainer, colors.success),
    SpBackendTestDisplay.failed => (colors.errorContainer, colors.error),
  };
  if (background == null || foreground == null || label.isEmpty) return null;
  return BullBadge(
    label: label,
    background: background,
    foreground: foreground,
    uppercase: true,
  );
}

/// Sheet body for the server settings (prototype `sp-settings` "Server
/// settings"): a display title above the editable form.
class SpServerSheet extends StatelessWidget {
  final String title;
  final Widget child;

  const SpServerSheet({super.key, required this.title, required this.child});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(
      BullSpacing.page,
      BullSpacing.xs,
      BullSpacing.page,
      BullSpacing.lg,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: context.bullType.sheetTitle.copyWith(
              color: context.bull.text,
            ),
          ),
        ),
        const Gap(BullSpacing.md),
        child,
      ],
    ),
  );
}

typedef SpBackendFieldData = ({
  String label,
  String value,
  SpBackendTestDisplay status,
  String statusLabel,
  ValueChanged<String> onChanged,
  VoidCallback onTest,
});

class SpBackendFormSection extends StatefulWidget {
  final Widget networkField;
  final Widget? extraFields;
  final SpBackendFieldData blindbit;
  final SpBackendFieldData electrum;
  final String testLabel;
  final String? fetchDefaultsLabel;
  final VoidCallback? onFetchDefaults;
  final bool isBusy;
  final Widget submit;
  final String? error;

  const SpBackendFormSection({
    super.key,
    required this.networkField,
    required this.blindbit,
    required this.electrum,
    required this.testLabel,
    required this.isBusy,
    required this.submit,
    this.extraFields,
    this.fetchDefaultsLabel,
    this.onFetchDefaults,
    this.error,
  });

  @override
  State<SpBackendFormSection> createState() => _SpBackendFormSectionState();
}

class _SpBackendFormSectionState extends State<SpBackendFormSection> {
  late final TextEditingController _blindbit;
  late final TextEditingController _electrum;

  @override
  void initState() {
    super.initState();
    _blindbit = TextEditingController(text: widget.blindbit.value);
    _electrum = TextEditingController(text: widget.electrum.value);
  }

  @override
  void didUpdateWidget(covariant SpBackendFormSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_blindbit.text != widget.blindbit.value) {
      _blindbit.text = widget.blindbit.value;
    }
    if (_electrum.text != widget.electrum.value) {
      _electrum.text = widget.electrum.value;
    }
  }

  @override
  void dispose() {
    _blindbit.dispose();
    _electrum.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      widget.networkField,
      const Gap(16),
      if (widget.fetchDefaultsLabel case final label?) ...[
        BullButton.secondary(onPressed: widget.onFetchDefaults, label: label),
        const Gap(16),
      ],
      _urlField(context, widget.blindbit, _blindbit),
      const Gap(12),
      _urlField(context, widget.electrum, _electrum),
      if (widget.extraFields case final fields?) ...[const Gap(16), fields],
      const Gap(24),
      widget.submit,
      if (widget.error case final error?) ...[
        const Gap(16),
        Text(
          error,
          style: context.bullType.body.copyWith(color: context.bull.error),
        ),
      ],
    ],
  );

  Widget _urlField(
    BuildContext context,
    SpBackendFieldData field,
    TextEditingController controller,
  ) {
    final editable =
        !widget.isBusy && field.status != SpBackendTestDisplay.testing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: BullInputText(
                label: field.label,
                controller: controller,
                value: controller.text,
                maxLines: 1,
                disabled: !editable,
                onChanged: field.onChanged,
              ),
            ),
            const Gap(8),
            BullButton.secondary(
              size: BullButtonSize.small,
              compact: true,
              label: widget.testLabel,
              onPressed: !editable || controller.text.isEmpty
                  ? null
                  : field.onTest,
              textStyle: context.bullType.caption,
            ),
          ],
        ),
        _status(context, field),
      ],
    );
  }

  Widget _status(BuildContext context, SpBackendFieldData field) {
    if (field.status == SpBackendTestDisplay.untested) {
      return const SizedBox(height: 4);
    }
    final color = switch (field.status) {
      SpBackendTestDisplay.connected => context.bull.success,
      SpBackendTestDisplay.failed => context.bull.error,
      _ => context.bull.outline,
    };
    final label = Text(
      field.statusLabel,
      style: context.bullType.label.copyWith(
        fontWeight: FontWeight.w400,
        color: color,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: field.status == SpBackendTestDisplay.connected
          ? Row(
              children: [
                Icon(Icons.check_circle, size: 14, color: color),
                const Gap(4),
                label,
              ],
            )
          : label,
    );
  }
}
