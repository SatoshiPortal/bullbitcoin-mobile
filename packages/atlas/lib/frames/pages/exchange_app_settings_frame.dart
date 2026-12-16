import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class ExchangeAppSettingsFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeAppSettingsFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => ExchangeAppSettingsPage(
      settingsAppSettingsTitle: 'App Settings',
      preferredLanguageLabel: 'Preferred Language',
      defaultCurrencyLabel: 'Default Currency',
      validationWarning:
          'Please set both language and currency preferences before saving.',
      saveButton: 'Save',
      emailNotificationsLabel: 'Email Notifications',
      emailNotificationsDescription:
          'Receive email notifications for orders and account updates',
      retryLabel: 'Retry',
      onBack: () =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-settings'),

      language: 'en',
      currency: 'CAD',
      emailEnabled: true,
      languages: const [
        (value: 'en', label: 'English'),
        (value: 'fr', label: 'French'),
      ],
      currencies: const [
        (value: 'CAD', label: 'CAD'),
        (value: 'EUR', label: 'EUR'),
      ],
      onLanguage: (_) {},
      onCurrency: (_) {},
      onEmail: (_) {},
      onSave: () {},
    ),
  );
}
