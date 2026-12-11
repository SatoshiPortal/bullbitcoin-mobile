import 'package:material_ui/material_ui.dart';

/// The common scrolling layout for the app and wallet settings lists.
class SettingsListPage extends StatelessWidget {
  final String title;
  final List<Widget> rows;
  final VoidCallback? onBack;

  const SettingsListPage({
    super.key,
    required this.title,
    required this.rows,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: onBack == null ? null : BackButton(onPressed: onBack),
      title: Text(title),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(children: rows),
        ),
      ),
    ),
  );
}
