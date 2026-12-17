import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef SpSettingsCopy = ({
  String title,
  String backendTitle,
  String walletTitle,
  String consoleTitle,
  String consoleEmpty,
  String clearConsole,
});

class SpSettingsNetwork extends StatelessWidget {
  final String network;
  final String label;
  final String helperText;

  const SpSettingsNetwork({
    super.key,
    required this.network,
    required this.label,
    required this.helperText,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    key: ValueKey('settings_network_$network'),
    initialValue: network,
    enabled: false,
    decoration: InputDecoration(labelText: label, helperText: helperText),
  );
}

class SpSettingsEntry extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool destructive;
  final VoidCallback? onTap;

  const SpSettingsEntry({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: icon,
    title: title,
    subtitle: subtitle,
    iconColor: destructive ? context.bull.error : null,
    textColor: destructive ? context.bull.error : null,
    onTap: onTap,
  );
}

class SpAutoScanEntry extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  const SpAutoScanEntry({
    super.key,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => BullSettingsEntryItem(
    icon: Icons.autorenew,
    title: title,
    subtitle: subtitle,
    trailing: Switch(value: enabled, onChanged: onChanged),
  );
}

class SpSettingsPage extends StatelessWidget {
  final SpSettingsCopy copy;
  final Widget backendForm;
  final List<Widget> walletEntries;
  final List<String> consoleLines;
  final VoidCallback onBack;
  final VoidCallback? onClearConsole;
  final bool isBusy;

  const SpSettingsPage({
    super.key,
    required this.copy,
    required this.backendForm,
    required this.walletEntries,
    required this.consoleLines,
    required this.onBack,
    this.onClearConsole,
    this.isBusy = false,
  });

  @override
  Widget build(BuildContext context) {
    final heading = context.bullType.body.copyWith(fontWeight: FontWeight.w500);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: Text(copy.title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(copy.backendTitle, style: heading),
              const Gap(8),
              backendForm,
              const Gap(24),
              Text(copy.walletTitle, style: heading),
              const Gap(4),
              ...walletEntries,
              const Gap(24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(copy.consoleTitle, style: heading),
                  BullButton.secondary(
                    size: BullButtonSize.small,
                    compact: true,
                    label: copy.clearConsole,
                    onPressed: onClearConsole,
                    textStyle: context.bullType.caption,
                  ),
                ],
              ),
              const Gap(8),
              Container(
                height: 240,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: context.bull.surface,
                  borderRadius: BorderRadius.circular(context.bullShapes.card),
                  border: Border.all(color: context.bull.border),
                ),
                child: consoleLines.isEmpty
                    ? Center(
                        child: Text(
                          copy.consoleEmpty,
                          style: context.bullType.label.copyWith(
                            fontWeight: FontWeight.w400,
                            color: context.bull.textMuted,
                          ),
                        ),
                      )
                    : ListView.builder(
                        reverse: true,
                        itemCount: consoleLines.length,
                        itemBuilder: (context, i) => Text(
                          consoleLines[consoleLines.length - 1 - i],
                          style: context.bullType.caption.copyWith(
                            fontFamily: 'monospace',
                            color: context.bull.onSurface,
                          ),
                        ),
                      ),
              ),
              if (isBusy) ...[
                const Gap(16),
                LinearProgressIndicator(
                  backgroundColor: context.bull.surface,
                  color: context.bull.primary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
