import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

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

final class RecoverBullSettingsCopy {
  const RecoverBullSettingsCopy({
    required this.title,
    required this.tor,
    required this.serverUrl,
    required this.urlHint,
    required this.edit,
    required this.monitoring,
    required this.cancel,
    required this.save,
    required this.learnMore,
  });

  final String title;
  final String tor;
  final String serverUrl;
  final String urlHint;
  final String edit;
  final String monitoring;
  final String cancel;
  final String save;
  final String learnMore;
}

/// The default RecoverBull route, without its nested flow or monitoring cubit.
class RecoverBullSettingsView extends StatefulWidget {
  const RecoverBullSettingsView({
    super.key,
    required this.data,
    required this.copy,
    required this.onBack,
    required this.onLearnMore,
    required this.onSave,
    required this.validateUrl,
    this.monitoringPanel,
    this.onOpenTorSettings,
    this.onMonitoringChanged,
  });

  final RecoverBullSettingsData data;
  final RecoverBullSettingsCopy copy;
  final VoidCallback onBack;
  final VoidCallback onLearnMore;
  final Future<bool> Function(String) onSave;
  final String? Function(String?) validateUrl;
  final Widget? monitoringPanel;
  final VoidCallback? onOpenTorSettings;
  final ValueChanged<bool>? onMonitoringChanged;

  @override
  State<RecoverBullSettingsView> createState() =>
      _RecoverBullSettingsViewState();
}

class _RecoverBullSettingsViewState extends State<RecoverBullSettingsView> {
  final _urlController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isEditing = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final saved = await widget.onSave(_urlController.text.trim());
    if (mounted && saved) setState(() => _isEditing = false);
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final copy = widget.copy;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: widget.onBack),
        title: BullText(
          copy.title,
          style: context.bullType.subtitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
          color: context.bull.onSurface,
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              ?widget.monitoringPanel,
              const Gap(16),
              if (widget.onOpenTorSettings case final openTor?) ...[
                BullSettingsEntryItem(
                  icon: Icons.vpn_lock,
                  title: copy.tor,
                  onTap: openTor,
                ),
                const Gap(24),
              ],
              Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  Expanded(
                    child: BullText(
                      copy.serverUrl,
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                      color: context.bull.onSurface,
                    ),
                  ),
                  if (!_isEditing && data.canEdit)
                    BullButton.secondary(
                      label: copy.edit,
                      onPressed: data.busy
                          ? null
                          : () {
                              _urlController.text = data.url;
                              setState(() => _isEditing = true);
                            },
                      size: BullButtonSize.small,
                      compact: true,
                    ),
                ],
              ),
              const Gap(12),
              if (_isEditing)
                Semantics(
                  label: copy.serverUrl,
                  child: TextFormField(
                    controller: _urlController,
                    validator: widget.validateUrl,
                    maxLines: null,
                    autofocus: true,
                    style: context.bullType.body,
                    decoration: InputDecoration(
                      hintText: copy.urlHint,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          context.bullShapes.input,
                        ),
                      ),
                      contentPadding: const EdgeInsets.all(16),
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: context.bull.cardBackground,
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.card,
                    ),
                    border: Border.all(color: context.bull.border),
                  ),
                  child: BullText(
                    data.url,
                    style: context.bullType.body,
                    color: context.bull.onSurface,
                  ),
                ),
              if (data.monitoringEnabled case final enabled?) ...[
                const Gap(16),
                Row(
                  children: [
                    BullCheckbox(
                      checked: enabled,
                      semanticLabel: copy.monitoring,
                      onChanged: widget.onMonitoringChanged,
                    ),
                    Expanded(
                      child: ExcludeSemantics(
                        child: BullText(
                          copy.monitoring,
                          style: context.bullType.body,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (data.failure case final failure?) ...[
                const Gap(12),
                BullText(
                  failure,
                  style: context.bullType.body.copyWith(
                    color: context.bull.error,
                  ),
                  maxLines: 4,
                ),
              ],
              const Spacer(),
              if (_isEditing) ...[
                Row(
                  children: [
                    Expanded(
                      child: BullButton.secondary(
                        label: copy.cancel,
                        onPressed: () => setState(() => _isEditing = false),
                      ),
                    ),
                    const Gap(8),
                    Expanded(
                      child: BullButton.primary(
                        label: copy.save,
                        onPressed: data.busy ? null : _save,
                      ),
                    ),
                  ],
                ),
                const Gap(16),
              ],
              Semantics(
                button: true,
                label: copy.learnMore,
                onTap: widget.onLearnMore,
                child: GestureDetector(
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onLearnMore,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: ExcludeSemantics(
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: .center,
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 20,
                                color: context.bull.primary,
                              ),
                              const Gap(8),
                              BullText(
                                copy.learnMore,
                                style: context.bullType.body,
                                color: context.bull.primary,
                              ),
                            ],
                          ),
                          // Include the existing bottom spacing in the target.
                          const Gap(24),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
