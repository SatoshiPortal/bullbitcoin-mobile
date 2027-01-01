import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/l10n/recoverbull_localizations.dart';

final class RecoverBullSettingsData {
  const RecoverBullSettingsData({
    required this.url,
    required this.canEdit,
    this.busy = false,
    this.monitoringEnabled,
    this.failure,
  });

  final String url;
  final bool canEdit;
  final bool busy;
  final bool? monitoringEnabled;
  final String? failure;
}

/// The default RecoverBull route, without its nested flow or monitoring cubit.
class RecoverBullSettingsPage extends StatefulWidget {
  const RecoverBullSettingsPage({
    super.key,
    required this.data,
    required this.onBack,
    required this.onLearnMore,
    required this.onSave,
    this.validateUrl,
    this.monitoringPanel,
    this.onOpenTorSettings,
    this.onMonitoringChanged,
  });

  final RecoverBullSettingsData data;
  final VoidCallback onBack;
  final VoidCallback onLearnMore;
  final Future<bool> Function(String) onSave;
  final String? Function(String?)? validateUrl;
  final Widget? monitoringPanel;
  final VoidCallback? onOpenTorSettings;
  final ValueChanged<bool>? onMonitoringChanged;

  @override
  State<RecoverBullSettingsPage> createState() =>
      _RecoverBullSettingsPageState();
}

class _RecoverBullSettingsPageState extends State<RecoverBullSettingsPage> {
  final _urlController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  late String _savedUrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _savedUrl = widget.data.url;
    _urlController.text = _savedUrl;
  }

  @override
  void didUpdateWidget(covariant RecoverBullSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data.url != oldWidget.data.url) {
      if (_urlController.text == _savedUrl) {
        _urlController.text = widget.data.url;
      }
      _savedUrl = widget.data.url;
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || widget.data.busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final value = _urlController.text.trim();
    setState(() => _saving = true);
    try {
      final saved = await widget.onSave(value);
      if (mounted && saved) {
        setState(() {
          _savedUrl = value;
          _urlController.value = TextEditingValue(
            text: value,
            selection: TextSelection.collapsed(offset: value.length),
          );
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final busy = data.busy || _saving;
    final copy = RecoverBullLocalizations.of(context);
    final colors = context.bull;
    String? validate(String? value) =>
        widget.validateUrl?.call(value) ??
        (value == null || value.trim().isEmpty
            ? copy.recoverbullSettingsUrlRequired
            : null);
    final changed = _urlController.text.trim() != _savedUrl;
    final canSave =
        data.canEdit &&
        !busy &&
        changed &&
        validate(_urlController.text) == null;
    final listRows = <Widget>[
      if (widget.onOpenTorSettings case final openTor?)
        SettingsListRow(
          icon: Icons.vpn_lock,
          title: copy.torTitle,
          onTap: openTor,
        ),
    ];

    return BullScaffold(
      appBar: SettingsPageBar(
        title: copy.recoverbullSettingsTitle,
        onBack: widget.onBack,
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: BullSpacing.page,
                    vertical: BullSpacing.md,
                  ),
                  child: Column(
                    crossAxisAlignment: .stretch,
                    children: [
                      if (widget.monitoringPanel case final panel?) ...[
                        panel,
                        const Gap(BullSpacing.md),
                      ],
                      if (data.canEdit)
                        BullTextFormField(
                          labelText: copy.recoverbullSettingsKeyServerUrl,
                          controller: _urlController,
                          validator: validate,
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          disabled: busy,
                          onChanged: (_) => setState(() {}),
                          maxLines: null,
                          hintText: copy.recoverbullSettingsUrlHint,
                        )
                      else
                        BullCopyField(
                          label: copy.recoverbullSettingsKeyServerUrl,
                          text: data.url,
                          copiedMessage: BullUiLocalizations.of(context)
                              .copiedToClipboard,
                        ),
                      if (data.failure case final failure?) ...[
                        const Gap(BullSpacing.sm),
                        BullText(
                          failure,
                          style: context.bullType.body.copyWith(
                            color: colors.error,
                          ),
                          maxLines: 4,
                        ),
                      ],
                      if (data.monitoringEnabled case final enabled?) ...[
                        const Gap(BullSpacing.md),
                        BullSwitchField(
                          label: copy.recoverbullMonitoringTitle,
                          value: enabled,
                          onChanged: widget.onMonitoringChanged,
                        ),
                      ],
                      if (listRows.isNotEmpty) ...[
                        const Gap(BullSpacing.md),
                        BullListGroup(children: listRows),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  BullSpacing.page,
                  BullSpacing.xs,
                  BullSpacing.page,
                  BullSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    if (changed && data.canEdit) ...[
                      Row(
                        children: [
                          Expanded(
                            child: BullButton.secondary(
                              label: copy.recoverbullSettingsCancel,
                              onPressed: busy
                                  ? null
                                  : () => setState(
                                      () => _urlController.text = _savedUrl,
                                    ),
                            ),
                          ),
                          const Gap(BullSpacing.xs),
                          Expanded(
                            child: BullButton.primary(
                              label: copy.recoverbullSettingsSave,
                              onPressed: canSave ? _save : null,
                            ),
                          ),
                        ],
                      ),
                      const Gap(BullSpacing.md),
                    ],
                    Semantics(
                      button: true,
                      label: copy.recoverbullLearnMore,
                      onTap: widget.onLearnMore,
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onLearnMore,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: BullSizes.touchTarget,
                          ),
                          child: ExcludeSemantics(
                            child: Row(
                              mainAxisAlignment: .center,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: colors.primaryText,
                                ),
                                const Gap(BullSpacing.xs),
                                BullText(
                                  copy.recoverbullLearnMore,
                                  style: context.bullType.label.copyWith(
                                    color: colors.primaryText,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The advisory notice is shared with the runtime monitoring panel.
class RecoverBullUnknownMonitoringNotice extends StatelessWidget {
  const RecoverBullUnknownMonitoringNotice({super.key});

  @override
  Widget build(BuildContext context) => BullText(
    RecoverBullLocalizations.of(context).recoverbullMonitoringUnknown,
    style: context.bullType.body.copyWith(fontWeight: FontWeight.w500),
  );
}
