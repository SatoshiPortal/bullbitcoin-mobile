import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

typedef ExchangeSettingsEntry = ({
  IconData icon,
  String label,
  VoidCallback? onTap,
});

class ExchangeSettingsView extends StatelessWidget {
  final String title;
  final List<ExchangeSettingsEntry> entries;
  final Widget accountActions;
  final VoidCallback? onBack;

  const ExchangeSettingsView({
    required this.title,
    required this.entries,
    required this.accountActions,
    this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // A route nested under the settings route, whose page is always
        // under it: the router's own pop is this screen's Back.
        automaticallyImplyLeading: true,
        leading: onBack == null ? null : BackButton(onPressed: onBack),
        title: Text(title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                for (final entry in entries)
                  BullSettingsEntryItem(
                    icon: entry.icon,
                    title: entry.label,
                    onTap: entry.onTap,
                  ),
                accountActions,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
