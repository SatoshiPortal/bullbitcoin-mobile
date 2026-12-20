import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'
    show Form, FormState, InputDecoration, TextFormField;

/// Uses the same modal chrome for both Tor settings sheets.
Future<T?> showTorSettingsSheet<T>(BuildContext context, Widget content) =>
    BullBottomSheet.show<T>(context: context, child: content);

class TorSettingsSheet extends StatelessWidget {
  final String title;
  final Widget panel;

  const TorSettingsSheet({super.key, required this.title, required this.panel});

  @override
  Widget build(BuildContext context) =>
      BullSheetContent(title: title, body: panel);
}

typedef TorPortCopy = ({
  String title,
  String number,
  String hint,
  String helper,
  String empty,
  String invalid,
  String range,
  String done,
  String save,
});

final class TorPortInputSheet extends StatefulWidget {
  final int currentPort;
  final TorPortCopy copy;
  final ValueChanged<int> onSave;

  const TorPortInputSheet({
    super.key,
    required this.currentPort,
    required this.copy,
    required this.onSave,
  });

  @override
  State<TorPortInputSheet> createState() => _TorPortInputSheetState();
}

final class _TorPortInputSheetState extends State<TorPortInputSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _controller = TextEditingController(
    text: widget.currentPort.toString(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    final copy = widget.copy;
    if (value == null || value.isEmpty) return copy.empty;
    final port = int.tryParse(value);
    if (port == null) return copy.invalid;
    if (port < 1 || port > 65535) return copy.range;
    return null;
  }

  void _submit() {
    if (_formKey.currentState?.validate() != true) return;
    if (int.tryParse(_controller.text) case final port?) widget.onSave(port);
  }

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: widget.copy.title,
    body: BullKeyboardActions(
      doneText: widget.copy.done,
      disableScroll: true,
      onDone: _submit,
      child: Form(
        key: _formKey,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: BullSpacing.md),
          child: TextFormField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: widget.copy.number,
              hintText: widget.copy.hint,
              helperText: widget.copy.helper,
            ),
            validator: _validate,
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
      ),
    ),
    footer: BullButton.primary(
      label: widget.copy.save,
      uppercase: true,
      onPressed: _submit,
    ),
  );
}

typedef TorStatusActionData = ({String label, VoidCallback onPressed});

typedef TorStatusData = ({
  IconData icon,
  BullStatusTone tone,
  String title,
  String? description,
  TorStatusActionData? action,
  bool showProgress,
  double? progress,
});

typedef TorRowData = ({String title, String? subtitle, VoidCallback onTap});

final class TorSettingsPage extends StatelessWidget {
  final String title;
  final Widget panel;
  final VoidCallback onBack;

  const TorSettingsPage({
    super.key,
    required this.title,
    required this.panel,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) => BullPageShell(
    title: title,
    onBack: onBack,
    resizeToAvoidBottomInset: false,
    body: panel,
  );
}

/// Tor settings content shared by the full page, modal, and web atlas.
final class TorSettingsContent extends StatelessWidget {
  final String connectionTitle;
  final Widget status;
  final String settingsTitle;
  final TorRowData proxy;
  final TorRowData? advanced;
  final String routingNote;

  const TorSettingsContent({
    super.key,
    required this.connectionTitle,
    required this.status,
    required this.settingsTitle,
    required this.proxy,
    this.advanced,
    required this.routingNote,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullSectionHeader(
        title: connectionTitle,
        padding: const EdgeInsets.only(bottom: BullSpacing.xs),
        showDivider: true,
      ),
      const Gap(BullSpacing.md),
      status,
      const Gap(BullSpacing.sm),
      BullSectionHeader(title: settingsTitle, showDivider: true),
      BullListGroup(
        children: [
          BullListRow(
            title: proxy.title,
            value: proxy.subtitle,
            onTap: proxy.onTap,
          ),
          if (advanced case final row?)
            BullListRow(
              title: row.title,
              value: row.subtitle,
              onTap: row.onTap,
            ),
        ],
      ),
      const Gap(BullSpacing.md),
      Text(
        routingNote,
        style: context.bullType.caption.copyWith(color: context.bull.textMuted),
      ),
    ],
  );
}

final class TorConnectionStatus extends StatelessWidget {
  final TorStatusData data;

  const TorConnectionStatus({super.key, required this.data});

  @override
  Widget build(BuildContext context) => BullStatusBlock(
    icon: data.icon,
    tone: data.tone,
    title: data.title,
    description: data.description,
    progress: data.showProgress
        ? Row(
            children: [
              const BullLoader.small(),
              if (data.progress case final p? when p > 0) ...[
                const Gap(BullSpacing.sm),
                Text(
                  '${(p.clamp(0.0, 1.0) * 100).round()}%',
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                ),
              ],
            ],
          )
        : null,
    action: switch (data.action) {
      final action? => BullButton.primary(
        label: action.label,
        uppercase: true,
        onPressed: action.onPressed,
      ),
      null => null,
    },
  );
}

final class TorTransportSheet<T> extends StatelessWidget {
  final String title;
  final List<T> options;
  final T selected;
  final String Function(T) label;
  final String Function(T) description;
  final ValueChanged<T> onSelected;
  final VoidCallback onClose;

  const TorTransportSheet({
    super.key,
    required this.title,
    required this.options,
    required this.selected,
    required this.label,
    required this.description,
    required this.onSelected,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) => BullPickerSheet<T>(
    title: title,
    options: options,
    isSelected: (option) => option == selected,
    label: label,
    subtitle: description,
    onSelected: (_, option) => onSelected(option),
    onClose: onClose,
  );
}

/// Bottom sheet for choosing between embedded Tor and an external proxy.
final class TorProxySheet extends StatefulWidget {
  final String title;
  final String embeddedLabel;
  final String externalLabel;
  final String portTitle;
  final String portSubtitle;
  final VoidCallback onEditPort;
  final String helpTitle;
  final String learnAboutOrbotLabel;
  final VoidCallback onLearnAboutOrbot;
  final String orbotVpnNote;
  final String saveLabel;
  final bool initialExternal;
  final ValueChanged<bool> onSave;

  const TorProxySheet({
    super.key,
    required this.title,
    required this.embeddedLabel,
    required this.externalLabel,
    required this.portTitle,
    required this.portSubtitle,
    required this.onEditPort,
    required this.helpTitle,
    required this.learnAboutOrbotLabel,
    required this.onLearnAboutOrbot,
    required this.orbotVpnNote,
    required this.saveLabel,
    required this.initialExternal,
    required this.onSave,
  });

  @override
  State<TorProxySheet> createState() => _TorProxySheetState();
}

final class _TorProxySheetState extends State<TorProxySheet> {
  late bool _external = widget.initialExternal;

  @override
  Widget build(BuildContext context) => BullSheetContent(
    title: widget.title,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BullPickerRow(
          label: widget.embeddedLabel,
          selected: !_external,
          onPressed: () => setState(() => _external = false),
        ),
        BullPickerRow(
          label: widget.externalLabel,
          selected: _external,
          onPressed: () => setState(() => _external = true),
        ),
        BullListRow(
          title: widget.portTitle,
          value: widget.portSubtitle,
          onTap: widget.onEditPort,
        ),
        BullSectionHeader(title: widget.helpTitle),
        Text(
          widget.orbotVpnNote,
          style: context.bullType.caption.copyWith(
            color: context.bull.textMuted,
          ),
        ),
        const Gap(BullSpacing.xs),
        BullTextLink(
          text: widget.learnAboutOrbotLabel,
          uppercase: true,
          bold: true,
          onTap: widget.onLearnAboutOrbot,
        ),
        const Gap(BullSpacing.md),
      ],
    ),
    footer: BullButton.primary(
      label: widget.saveLabel,
      uppercase: true,
      onPressed: () => widget.onSave(_external),
    ),
  );
}
