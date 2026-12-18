import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings_list_page.dart';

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
class RecoverBullSettingsPage extends StatefulWidget {
  const RecoverBullSettingsPage({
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
  State<RecoverBullSettingsPage> createState() =>
      _RecoverBullSettingsPageState();
}

class _RecoverBullSettingsPageState extends State<RecoverBullSettingsPage> {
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
    final colors = context.bull;
    final listRows = <Widget>[
      if (data.monitoringEnabled case final enabled?)
        MergeSemantics(
          child: BullListRow(
            icon: Icons.visibility_outlined,
            title: copy.monitoring,
            trailing: BullSwitch(
              value: enabled,
              onChanged: widget.onMonitoringChanged,
            ),
          ),
        ),
      if (widget.onOpenTorSettings case final openTor?)
        SettingsListRow(icon: Icons.vpn_lock, title: copy.tor, onTap: openTor),
    ];

    return BullScaffold(
      appBar: SettingsPageBar(title: copy.title, onBack: widget.onBack),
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
                      Row(
                        mainAxisAlignment: .spaceBetween,
                        children: [
                          Expanded(
                            child: BullSectionHeader(title: copy.serverUrl),
                          ),
                          if (!_isEditing && data.canEdit) ...[
                            const Gap(BullSpacing.xs),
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
                        ],
                      ),
                      const Gap(BullSpacing.xs),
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
                              contentPadding: const EdgeInsets.all(
                                BullSpacing.md,
                              ),
                            ),
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.all(BullSpacing.md),
                          decoration: BoxDecoration(
                            color: colors.cardBackground,
                            borderRadius: BorderRadius.circular(
                              context.bullShapes.input,
                            ),
                            border: Border.all(color: colors.border),
                          ),
                          child: BullText(
                            data.url,
                            style: context.bullType.body,
                            color: colors.onSurface,
                          ),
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
                    if (_isEditing) ...[
                      Row(
                        children: [
                          Expanded(
                            child: BullButton.secondary(
                              label: copy.cancel,
                              onPressed: () =>
                                  setState(() => _isEditing = false),
                            ),
                          ),
                          const Gap(BullSpacing.xs),
                          Expanded(
                            child: BullButton.primary(
                              label: copy.save,
                              onPressed: data.busy ? null : _save,
                            ),
                          ),
                        ],
                      ),
                      const Gap(BullSpacing.md),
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
                                  copy.learnMore,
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
